using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using static Harf.NativeMethods;

namespace Harf
{
    /// Watches every key press system-wide and rewrites letters according to the active
    /// TypingSession. Port of mac/Sources/KeyboardHook.swift.
    internal sealed class KeyboardHook : IDisposable
    {
        /// null = off: keys pass through untouched (the toggle key still works).
        public TypingSession Session;
        /// Raised (on the UI thread) when right Ctrl is tapped on its own.
        public event Action Toggle;
        /// Right Ctrl held on its own for half a second: start dictating.
        public event Action HoldStart;
        /// The held key was let go, or (hands-free) tapped again: finish dictating.
        public event Action HoldEnd;
        /// Another key or a click came while dictating: a shortcut, or the cursor moved, so stop at once.
        public event Action HoldCancel;
        /// Right Ctrl tapped twice: dictate hands-free until it is tapped again.
        public event Action DoubleTap;
        /// Set while dictating hands-free: a tap of right Ctrl then stops it, and other keys and clicks cancel it.
        public bool HandsFree;
        /// True right after dictation typed something, until a key, a click or another window: the next dictation
        /// then goes on after it with a space.
        public bool FollowsDictation;
        /// Return true to leave typing alone for now (e.g. while editing rules in Settings).
        public Func<bool> IsSuspended;

        public bool IsRunning => keyboardHook != IntPtr.Zero;

        /// Stamped on the keys Harf types itself, so it never rewrites its own output.
        private static readonly IntPtr Marker = (IntPtr)0x48415246; // "HARF"

        private readonly SynchronizationContext ui;
        private readonly LowLevelProc keyboardProc; // kept in fields so the GC can't collect them
        private readonly LowLevelProc mouseProc;
        private IntPtr keyboardHook = IntPtr.Zero;
        private IntPtr mouseHook = IntPtr.Zero;
        private IntPtr lastForeground = IntPtr.Zero;
        private bool rightCtrlHeld;
        private bool rightCtrlClean;
        private int rightCtrlDownAt;
        /// A tap is shorter than this; a hold that lasts this long starts dictation (ms).
        private const int HoldTime = 500;
        /// Two taps closer than this are a double tap; a single tap's toggle waits this long to be sure (ms).
        private const int DoubleTapTime = 350;
        private bool holding;
        private int? lastTapAt;
        private readonly System.Windows.Forms.Timer holdTimer = new System.Windows.Forms.Timer { Interval = HoldTime };
        private readonly System.Windows.Forms.Timer toggleTimer = new System.Windows.Forms.Timer { Interval = DoubleTapTime };

        /// Keys that move the cursor or end a word: forget the current word.
        private static readonly HashSet<int> WordBreakers = new HashSet<int>
        {
            0x09, 0x0D, 0x1B, 0x20,       // Tab, Enter, Escape, Space
            0x21, 0x22, 0x23, 0x24,       // Page Up, Page Down, End, Home
            0x25, 0x26, 0x27, 0x28,       // arrows
            0x2D, 0x2E,                   // Insert, Delete
        };

        /// Pressing these alone doesn't type anything and doesn't end the word.
        private static readonly HashSet<int> Modifiers = new HashSet<int>
        {
            0x10, 0x11, 0x12,             // Shift, Ctrl, Alt
            0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5,
            0x14, 0x90, 0x91,             // Caps Lock, Num Lock, Scroll Lock
            0x5B, 0x5C,                   // Windows keys
        };

        public KeyboardHook(SynchronizationContext uiContext)
        {
            ui = uiContext;
            keyboardProc = KeyboardCallback;
            mouseProc = MouseCallback;
            holdTimer.Tick += (s, e) =>
            {
                holdTimer.Stop();
                if (!rightCtrlHeld || !rightCtrlClean) return;
                holding = true;
                ToggleNow();
                HoldStart?.Invoke();
            };
            toggleTimer.Tick += (s, e) =>
            {
                toggleTimer.Stop();
                lastTapAt = null;
                Toggle?.Invoke();
            };
        }

        public bool Start()
        {
            if (IsRunning) return true;
            var module = GetModuleHandle(null);
            keyboardHook = SetWindowsHookEx(WH_KEYBOARD_LL, keyboardProc, module, 0);
            mouseHook = SetWindowsHookEx(WH_MOUSE_LL, mouseProc, module, 0);
            return IsRunning;
        }

        public void Dispose()
        {
            if (keyboardHook != IntPtr.Zero) UnhookWindowsHookEx(keyboardHook);
            if (mouseHook != IntPtr.Zero) UnhookWindowsHookEx(mouseHook);
            keyboardHook = mouseHook = IntPtr.Zero;
        }

        private IntPtr KeyboardCallback(int nCode, IntPtr wParam, IntPtr lParam)
        {
            try
            {
                if (nCode >= 0)
                {
                    var info = Marshal.PtrToStructure<KBDLLHOOKSTRUCT>(lParam);
                    if (info.dwExtraInfo != Marker && HandleKey((int)wParam, info))
                        return (IntPtr)1; // swallow the original key
                }
            }
            catch
            {
                // Never let an error break the user's typing.
                Session?.Reset();
            }
            return CallNextHookEx(IntPtr.Zero, nCode, wParam, lParam);
        }

        private IntPtr MouseCallback(int nCode, IntPtr wParam, IntPtr lParam)
        {
            if (nCode >= 0)
            {
                int message = (int)wParam;
                if (message == WM_LBUTTONDOWN || message == WM_RBUTTONDOWN || message == WM_MBUTTONDOWN)
                {
                    // A click can move the cursor anywhere.
                    ToggleNow();
                    rightCtrlClean = false;
                    Interrupt();
                    FollowsDictation = false;
                    Session?.Reset();
                }
            }
            return CallNextHookEx(IntPtr.Zero, nCode, wParam, lParam);
        }

        /// Returns true when the original key should be swallowed.
        private bool HandleKey(int message, KBDLLHOOKSTRUCT info)
        {
            bool down = message == WM_KEYDOWN || message == WM_SYSKEYDOWN;
            bool up = message == WM_KEYUP || message == WM_SYSKEYUP;
            int vk = (int)info.vkCode;

            // Right Ctrl on its own: a tap toggles Harf on/off, a double tap dictates hands-free, holding it dictates
            // until it is let go.
            if (vk == VK_RCONTROL)
            {
                if (down && !rightCtrlHeld)
                {
                    rightCtrlHeld = true;
                    rightCtrlClean = true;
                    rightCtrlDownAt = Environment.TickCount;
                    holdTimer.Stop();
                    holdTimer.Start();
                }
                else if (up)
                {
                    holdTimer.Stop();
                    if (holding)
                    {
                        holding = false;
                        ui.Post(_ => HoldEnd?.Invoke(), null);
                    }
                    else if (rightCtrlClean && unchecked(Environment.TickCount - rightCtrlDownAt) < HoldTime)
                    {
                        Tapped();
                    }
                    rightCtrlHeld = false;
                    rightCtrlClean = false;
                }
                return false;
            }
            if (!down) return false;
            // A tap's toggle still waiting for a second tap happens now, before this key is typed.
            ToggleNow();
            rightCtrlClean = false;
            Interrupt();
            FollowsDictation = false;

            var session = Session;
            if (session == null || Modifiers.Contains(vk)) return false;
            if (IsSuspended?.Invoke() == true)
            {
                session.Reset();
                return false;
            }

            // Switching windows moves the cursor: forget the half-typed word.
            var foreground = GetForegroundWindow();
            if (foreground != lastForeground)
            {
                lastForeground = foreground;
                session.Reset();
            }

            // Shortcuts (Ctrl+C, Alt+F4, Win+…, AltGr letters) are not typing.
            if (IsDown(VK_CONTROL) || IsDown(VK_MENU) || IsDown(VK_LWIN) || IsDown(VK_RWIN))
            {
                session.Reset();
                return false;
            }
            if (vk == VK_BACK)
            {
                session.Backspace();
                return false;
            }
            if (WordBreakers.Contains(vk))
            {
                session.Reset();
                return false;
            }

            var ch = TypedChar(info, foreground);
            if (ch == null)
            {
                session.Reset();
                return false;
            }

            var action = session.Type(ch.Value);
            if (action.PassThrough) return false;
            Send(action.DeleteCount, action.Insert);
            return true;
        }

        private void Tapped()
        {
            int now = Environment.TickCount;
            if (HandsFree)
            {
                lastTapAt = null;
                ui.Post(_ => HoldEnd?.Invoke(), null);
            }
            else if (lastTapAt is int last && unchecked(now - last) < DoubleTapTime)
            {
                lastTapAt = null;
                toggleTimer.Stop();
                ui.Post(_ => DoubleTap?.Invoke(), null);
            }
            else
            {
                lastTapAt = now;
                toggleTimer.Stop();
                toggleTimer.Start();
            }
        }

        /// A single tap's toggle that is still waiting for a possible second tap happens at once.
        private void ToggleNow()
        {
            if (!toggleTimer.Enabled) return;
            toggleTimer.Stop();
            lastTapAt = null;
            Toggle?.Invoke();
        }

        /// Another key or a click while dictating: stop at once.
        private void Interrupt()
        {
            holdTimer.Stop();
            if (holding || HandsFree)
            {
                holding = false;
                ui.Post(_ => HoldCancel?.Invoke(), null);
            }
        }

        /// Changes what dictation typed: delete backspaces, then text. While right Ctrl is held for dictation, Windows
        /// would read them as Ctrl+Backspace (delete a word) and Ctrl+letters: Ctrl is let up around them, then pressed
        /// again, all marked as Harf's own so the hold goes on.
        public void ReplaceTyped(int delete, string text)
        {
            Session?.Reset();
            bool ctrl = IsDown(VK_RCONTROL);
            var inputs = new List<INPUT>();
            if (ctrl) inputs.Add(Key((ushort)VK_RCONTROL, 0, KEYEVENTF_KEYUP | KEYEVENTF_EXTENDEDKEY));
            for (int i = 0; i < delete; i++)
            {
                inputs.Add(Key((ushort)VK_BACK, 0, 0));
                inputs.Add(Key((ushort)VK_BACK, 0, KEYEVENTF_KEYUP));
            }
            foreach (var c in text)
            {
                inputs.Add(Key(0, c, KEYEVENTF_UNICODE));
                inputs.Add(Key(0, c, KEYEVENTF_UNICODE | KEYEVENTF_KEYUP));
            }
            if (ctrl) inputs.Add(Key((ushort)VK_RCONTROL, 0, KEYEVENTF_EXTENDEDKEY));
            if (inputs.Count > 0)
                SendInput((uint)inputs.Count, inputs.ToArray(), Marshal.SizeOf(typeof(INPUT)));
        }

        private static bool IsDown(int vk) => (GetAsyncKeyState(vk) & 0x8000) != 0;

        /// The character this key types with the focused window's keyboard layout, or null.
        private static char? TypedChar(KBDLLHOOKSTRUCT info, IntPtr foreground)
        {
            var layout = GetKeyboardLayout(GetWindowThreadProcessId(foreground, IntPtr.Zero));
            var state = new byte[256];
            if (IsDown(VK_SHIFT)) state[VK_SHIFT] = 0x80;
            if ((GetKeyState(VK_CAPITAL) & 0x0001) != 0) state[VK_CAPITAL] = 0x01;
            var buffer = new StringBuilder(8);
            // Flag 4: don't disturb the keyboard state (dead keys) of the app being typed in.
            int count = ToUnicodeEx(info.vkCode, info.scanCode, state, buffer, buffer.Capacity, 4, layout);
            return count == 1 ? buffer[0] : (char?)null;
        }

        /// Presses Backspace deleteCount times, then types text.
        private static void Send(int deleteCount, string text)
        {
            var inputs = new List<INPUT>();
            for (int i = 0; i < deleteCount; i++)
            {
                inputs.Add(Key((ushort)VK_BACK, 0, 0));
                inputs.Add(Key((ushort)VK_BACK, 0, KEYEVENTF_KEYUP));
            }
            foreach (var c in text)
            {
                inputs.Add(Key(0, c, KEYEVENTF_UNICODE));
                inputs.Add(Key(0, c, KEYEVENTF_UNICODE | KEYEVENTF_KEYUP));
            }
            if (inputs.Count > 0)
                SendInput((uint)inputs.Count, inputs.ToArray(), Marshal.SizeOf(typeof(INPUT)));
        }

        private static INPUT Key(ushort vk, ushort scan, uint flags) => new INPUT
        {
            type = INPUT_KEYBOARD,
            u = new InputUnion
            {
                ki = new KEYBDINPUT { wVk = vk, wScan = scan, dwFlags = flags, dwExtraInfo = Marker },
            },
        };
    }
}
