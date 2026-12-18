using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;

namespace Harf
{
    /// Records from the microphone while right Ctrl is held and turns the speech into words as it comes, on this PC.
    /// Port of mac/Sources/Dictation.swift and mac/Speech/main.swift. tinyasr runs inside Harf on a thread of its own;
    /// its models are let go after ten minutes without dictation. tinyasr.dll and the models are built into Harf.exe
    /// and unpacked to %LOCALAPPDATA%\Harf\Speech the first time someone dictates.
    /// Everything public is called on the UI thread, and its events come on it.
    internal sealed class Dictation : IDisposable
    {
        public enum State { Idle, Listening, Finishing }

        public State Current { get; private set; }
        public event Action<State> StateChanged;
        /// The language this dictation is in, once known, and again when the speaker switches English and Russian.
        public event Action<Spoken> LanguageHeard;
        public event Action<List<SpeechEvent>> Heard;
        /// How loud the microphone is, 0…1, ten times a second while listening.
        public event Action<float> Level;
        public event Action<string> Problem;

        /// tinyasr.dll is built for 64-bit Intel and AMD Windows.
        public static bool Supported =>
            Environment.Is64BitProcess && RuntimeInformation.ProcessArchitecture == Architecture.X64 && HasSpeechFiles;

        private static bool HasSpeechFiles => typeof(Dictation).Assembly.GetManifestResourceNames().Contains(Resource + "tinyasr.dll");

        private const string Resource = "Harf.speech.";
        private static readonly string[] Files = { "tinyasr.dll", "uz.tzf", "en-ru-uk.tzf", "silero_vad.onnx", "tinylid.bin" };
        private static readonly TimeSpan KeepModels = TimeSpan.FromMinutes(10);
        private static readonly TimeSpan Longest = TimeSpan.FromMinutes(5);

        private readonly SynchronizationContext ui;
        private readonly BlockingCollection<Action> work = new BlockingCollection<Action>();
        private readonly Thread worker;
        private Microphone microphone;
        private readonly System.Windows.Forms.Timer unloadTimer;
        private readonly System.Windows.Forms.Timer longestTimer;
        /// Counts dictations, so words from one that was cancelled are dropped. Changed on the UI thread.
        private volatile int number;

        // On the worker thread only.
        private string folder;
        private readonly Dictionary<string, SpeechModel> models = new Dictionary<string, SpeechModel>();
        private LanguageDetector detector;
        private SpeechStream stream;
        private int streamNumber;
        private readonly List<float> unsure = new List<float>();
        private int triedAt;
        private UzbekAlphabet? detectingFor;
        private string reading, announced;
        /// The language of the dictation, and its audio so far (from the start of tinyasr's session, whose word
        /// times count from there): in Uzbek, each finished sentence's audio is checked for English.
        private Spoken? speaking;
        private readonly List<float> heard = new List<float>();

        public Dictation(SynchronizationContext ui)
        {
            this.ui = ui;
            worker = new Thread(() =>
            {
                foreach (var job in work.GetConsumingEnumerable()) job();
            }) { IsBackground = true, Name = "Harf dictation", Priority = ThreadPriority.AboveNormal };
            worker.Start();
            unloadTimer = new System.Windows.Forms.Timer { Interval = (int)KeepModels.TotalMilliseconds };
            unloadTimer.Tick += (s, e) =>
            {
                unloadTimer.Stop();
                if (Current == State.Idle) work.Add(Unload);
            };
            longestTimer = new System.Windows.Forms.Timer { Interval = (int)Longest.TotalMilliseconds };
            longestTimer.Tick += (s, e) => Finish();
        }

        public void Start(DictationLanguage language, UzbekAlphabet uzbek)
        {
            if (Current != State.Idle) return;
            if (!Supported)
            {
                Problem?.Invoke(L.T("win.dictation.unavailable"));
                return;
            }
            int current = ++number;
            work.Add(() => Begin(current, language, uzbek));
            try
            {
                microphone = new Microphone(samples => Captured(samples, current));
            }
            catch (Exception ex)
            {
                number++;
                Problem?.Invoke(L.T("dictation.noMic") + "\n\n" + ex.Message);
                return;
            }
            SetState(State.Listening);
            longestTimer.Start();
        }

        /// Stops listening; the words still being worked out come in a moment later, then it is idle again.
        public void Finish()
        {
            if (Current != State.Listening) return;
            StopMicrophone();
            SetState(State.Finishing);
            int current = number;
            work.Add(() => End(current));
        }

        /// Stops at once and drops whatever is still on its way (another key or a click came: the cursor may have moved).
        public void Cancel()
        {
            if (Current == State.Idle) return;
            StopMicrophone();
            number++;
            work.Add(() =>
            {
                stream?.Dispose();
                stream = null;
                unsure.Clear();
                detectingFor = null;
            });
            SetState(State.Idle);
        }

        public void Dispose()
        {
            StopMicrophone();
            work.Add(Unload);
            work.CompleteAdding();
        }

        private void SetState(State state)
        {
            Current = state;
            if (state == State.Idle) unloadTimer.Start(); else unloadTimer.Stop();
            StateChanged?.Invoke(state);
        }

        private void StopMicrophone()
        {
            longestTimer.Stop();
            microphone?.Dispose();
            microphone = null;
        }

        /// On the microphone's thread.
        private void Captured(float[] samples, int current)
        {
            double power = 0;
            foreach (var s in samples) power += s * s;
            double decibels = 10 * Math.Log10(Math.Max(power / samples.Length, 1e-10));
            float level = (float)Math.Min(1, Math.Max(0, (decibels + 55) / 40));
            Post(current, () => Level?.Invoke(level));
            work.Add(() => Push(samples, current));
        }

        /// Runs `action` on the UI thread if this dictation is still the one going on.
        private void Post(int current, Action action) => ui.Post(_ => { if (current == number) action(); }, null);

        // MARK: On the worker thread

        private void Begin(int current, DictationLanguage language, UzbekAlphabet uzbek)
        {
            streamNumber = current;
            stream?.Dispose();
            stream = null;
            speaking = null;
            heard.Clear();
            unsure.Clear();
            triedAt = 0;
            detectingFor = null;
            try
            {
                Prepare();
                var spoken = Speaking.Of(language, uzbek);
                if (spoken != null)
                {
                    Listen(spoken.Value, current);
                }
                else
                {
                    if (detector == null)
                        detector = new LanguageDetector(Read("tinylid.bin"), Read("silero_vad.onnx"), "uz", "en", "ru");
                    detectingFor = uzbek;
                }
            }
            catch (Exception ex)
            {
                Fail(ex, current);
            }
        }

        private void Push(float[] samples, int current)
        {
            if (streamNumber != current) return;
            try
            {
                if (stream != null)
                {
                    heard.AddRange(samples);
                    Deliver(stream.Push(samples), current);
                }
                else if (detectingFor is UzbekAlphabet uzbek && detector != null)
                {
                    // Ask the detector every quarter of a second of new audio until it is sure.
                    unsure.AddRange(samples);
                    if (unsure.Count - triedAt < 4000) return;
                    triedAt = unsure.Count;
                    var code = detector.Detect(unsure.ToArray());
                    if (code != null && Speaking.Detected(code, uzbek) is Spoken spoken) Listen(spoken, current);
                }
            }
            catch (Exception ex)
            {
                Fail(ex, current);
            }
        }

        private void End(int current)
        {
            var events = new List<SpeechEvent>();
            if (streamNumber == current)
            {
                try
                {
                    // Let go before the language was clear: the likeliest one, if there was any speech at all.
                    if (stream == null && detectingFor is UzbekAlphabet uzbek && detector != null
                        && detector.Detect(unsure.ToArray(), true) is string code && Speaking.Detected(code, uzbek) is Spoken spoken)
                        Listen(spoken, current);
                    if (stream != null) events = Delivered(stream.Finish(), current);
                }
                catch (Exception ex)
                {
                    Fail(ex, current);
                }
            }
            stream?.Dispose();
            stream = null;
            heard.Clear();
            unsure.Clear();
            detectingFor = null;
            Post(current, () =>
            {
                Heard?.Invoke(events);
                SetState(State.Idle);
            });
        }

        /// Starts recognizing in `spoken`, beginning with any audio kept while finding out the language.
        private void Listen(Spoken spoken, int current)
        {
            detectingFor = null;
            stream = new SpeechStream(Model(spoken.ModelFile()), spoken.Languages());
            speaking = spoken;
            heard.Clear();
            reading = null;
            announced = spoken.Code();
            Post(current, () => LanguageHeard?.Invoke(spoken));
            if (unsure.Count == 0) return;
            var kept = unsure.ToArray();
            unsure.Clear();
            heard.AddRange(kept);
            Deliver(stream.Push(kept), current);
        }

        private void Deliver(List<SpeechEvent> events, int current)
        {
            var delivered = Delivered(events, current);
            if (delivered.Count > 0) Post(current, () => Heard?.Invoke(delivered));
        }

        /// Allowed English and Russian, tinyasr says when it reads in the other. Its quick re-readings go back and
        /// forth, so the bar is told only when a sentence is finished in the other language.
        private List<SpeechEvent> Delivered(List<SpeechEvent> events, int current)
        {
            foreach (var e in events)
            {
                if (e.Type == "language") reading = e.Language;
                if (e.Type != "commit") continue;
                if (reading != null && reading != announced && Speaking.Detected(reading, UzbekAlphabet.Latin) is Spoken spoken)
                {
                    announced = reading;
                    Post(current, () => LanguageHeard?.Invoke(spoken));
                }
                if (speaking?.Alphabet() != null && IsEnglish(e.Words))
                    foreach (var word in e.Words) word.English = true;
            }
            return events;
        }

        /// Whether the detector is sure a finished sentence of Uzbek dictation was said in English.
        private bool IsEnglish(List<SpeechWord> words)
        {
            if (words.Count == 0) return false;
            if (detector == null)
            {
                try { detector = new LanguageDetector(Read("tinylid.bin"), Read("silero_vad.onnx"), "uz", "en", "ru"); }
                catch (Exception) { return false; }
            }
            int to = Math.Min(heard.Count, (int)((words[words.Count - 1].End + 0.15) * 16000));
            int from = Math.Max(Math.Max(0, (int)((words[0].Start - 0.15) * 16000)), to - 15 * 16000);
            if (to - from <= 16000) return false;
            return detector.IsSurely("en", heard.GetRange(from, to - from).ToArray());
        }

        private void Fail(Exception ex, int current)
        {
            stream?.Dispose();
            stream = null;
            unsure.Clear();
            detectingFor = null;
            Post(current, () =>
            {
                Cancel();
                Problem?.Invoke(L.T("dictation.failed") + "\n\n" + ex.Message);
            });
        }

        private void Unload()
        {
            stream?.Dispose();
            stream = null;
            foreach (var model in models.Values) model.Dispose();
            models.Clear();
            detector?.Dispose();
            detector = null;
        }

        private SpeechModel Model(string file)
        {
            if (!models.TryGetValue(file, out var model))
            {
                model = new SpeechModel(Read(file), Read("silero_vad.onnx"));
                models[file] = model;
            }
            return model;
        }

        private byte[] Read(string file) => File.ReadAllBytes(Path.Combine(folder, file));

        /// Unpacks tinyasr.dll and the models from Harf.exe (once per version) and loads the DLL.
        private void Prepare()
        {
            if (folder != null) return;
            var version = typeof(Dictation).Assembly.GetName().Version.ToString();
            var target = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Harf", "Speech", version);
            Directory.CreateDirectory(target);
            foreach (var file in Files)
            {
                var path = Path.Combine(target, file);
                if (File.Exists(path)) continue;
                var assembly = typeof(Dictation).Assembly;
                bool packed = file != "tinyasr.dll";
                using (var resource = assembly.GetManifestResourceStream(Resource + file + (packed ? ".gz" : "")))
                {
                    if (resource == null) throw new FileNotFoundException("Harf.exe has no " + file);
                    var partial = path + ".part";
                    using (var output = File.Create(partial))
                    using (var input = packed ? (Stream)new GZipStream(resource, CompressionMode.Decompress) : resource)
                        input.CopyTo(output);
                    File.Move(partial, path);
                }
            }
            if (LoadLibrary(Path.Combine(target, "tinyasr.dll")) == IntPtr.Zero)
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            folder = target;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr LoadLibrary(string path);
    }

    /// The default microphone, through Windows' own waveIn: 16 kHz mono, in tenth-of-a-second pieces.
    internal sealed class Microphone : IDisposable
    {
        private const int Rate = 16000;
        private const int PieceSamples = 1600;
        private const int Pieces = 4;
        private const uint CALLBACK_EVENT = 0x00050000;
        private const uint WHDR_DONE = 0x00000001;
        private static readonly UIntPtr WAVE_MAPPER = new UIntPtr(0xFFFFFFFFu);

        private IntPtr handle;
        private readonly IntPtr[] headers = new IntPtr[Pieces];
        private readonly IntPtr[] buffers = new IntPtr[Pieces];
        private readonly AutoResetEvent ready = new AutoResetEvent(false);
        private readonly Thread thread;
        private readonly Action<float[]> heard;
        private volatile bool stopping;
        private static readonly int HeaderSize = Marshal.SizeOf(typeof(WAVEHDR));

        public Microphone(Action<float[]> heard)
        {
            this.heard = heard;
            var format = new WAVEFORMATEX
            {
                wFormatTag = 1, // PCM
                nChannels = 1,
                nSamplesPerSec = Rate,
                wBitsPerSample = 16,
                nBlockAlign = 2,
                nAvgBytesPerSec = Rate * 2,
            };
            int result = waveInOpen(out handle, WAVE_MAPPER, ref format, ready.SafeWaitHandle.DangerousGetHandle(), IntPtr.Zero, CALLBACK_EVENT);
            if (result != 0) throw new InvalidOperationException("waveInOpen: " + result);
            for (int i = 0; i < Pieces; i++)
            {
                buffers[i] = Marshal.AllocHGlobal(PieceSamples * 2);
                headers[i] = Marshal.AllocHGlobal(HeaderSize);
                Marshal.StructureToPtr(new WAVEHDR { lpData = buffers[i], dwBufferLength = PieceSamples * 2 }, headers[i], false);
                waveInPrepareHeader(handle, headers[i], HeaderSize);
                waveInAddBuffer(handle, headers[i], HeaderSize);
            }
            thread = new Thread(Loop) { IsBackground = true, Name = "Harf microphone", Priority = ThreadPriority.Highest };
            thread.Start();
            result = waveInStart(handle);
            if (result != 0)
            {
                Dispose();
                throw new InvalidOperationException("waveInStart: " + result);
            }
        }

        private void Loop()
        {
            var raw = new short[PieceSamples];
            while (!stopping)
            {
                ready.WaitOne(200);
                for (int i = 0; i < Pieces && !stopping; i++)
                {
                    var header = Marshal.PtrToStructure<WAVEHDR>(headers[i]);
                    if ((header.dwFlags & WHDR_DONE) == 0) continue;
                    int count = (int)header.dwBytesRecorded / 2;
                    if (count > 0)
                    {
                        Marshal.Copy(buffers[i], raw, 0, count);
                        var samples = new float[count];
                        for (int k = 0; k < count; k++) samples[k] = raw[k] / 32768f;
                        heard(samples);
                    }
                    waveInAddBuffer(handle, headers[i], HeaderSize);
                }
            }
        }

        public void Dispose()
        {
            if (handle == IntPtr.Zero) return;
            stopping = true;
            ready.Set();
            thread?.Join(1000);
            waveInReset(handle);
            for (int i = 0; i < Pieces; i++)
            {
                if (headers[i] == IntPtr.Zero) continue;
                waveInUnprepareHeader(handle, headers[i], HeaderSize);
                Marshal.FreeHGlobal(headers[i]);
                Marshal.FreeHGlobal(buffers[i]);
                headers[i] = buffers[i] = IntPtr.Zero;
            }
            waveInClose(handle);
            handle = IntPtr.Zero;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct WAVEFORMATEX
        {
            public ushort wFormatTag;
            public ushort nChannels;
            public uint nSamplesPerSec;
            public uint nAvgBytesPerSec;
            public ushort nBlockAlign;
            public ushort wBitsPerSample;
            public ushort cbSize;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct WAVEHDR
        {
            public IntPtr lpData;
            public uint dwBufferLength;
            public uint dwBytesRecorded;
            public IntPtr dwUser;
            public uint dwFlags;
            public uint dwLoops;
            public IntPtr lpNext;
            public IntPtr reserved;
        }

        [DllImport("winmm.dll")]
        private static extern int waveInOpen(out IntPtr handle, UIntPtr deviceId, ref WAVEFORMATEX format, IntPtr callback, IntPtr instance, uint flags);
        [DllImport("winmm.dll")]
        private static extern int waveInPrepareHeader(IntPtr handle, IntPtr header, int size);
        [DllImport("winmm.dll")]
        private static extern int waveInUnprepareHeader(IntPtr handle, IntPtr header, int size);
        [DllImport("winmm.dll")]
        private static extern int waveInAddBuffer(IntPtr handle, IntPtr header, int size);
        [DllImport("winmm.dll")]
        private static extern int waveInStart(IntPtr handle);
        [DllImport("winmm.dll")]
        private static extern int waveInReset(IntPtr handle);
        [DllImport("winmm.dll")]
        private static extern int waveInClose(IntPtr handle);
    }
}
