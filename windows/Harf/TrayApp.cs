using System;
using System.Drawing;
using System.Linq;
using System.Threading;
using System.Windows.Forms;

namespace Harf
{
    /// The tray icon and its menu, and the welcome and settings windows. Port of mac/Sources/App.swift.
    internal sealed class TrayApp : ApplicationContext
    {
        private readonly NotifyIcon tray;
        private readonly ContextMenuStrip menu;
        private readonly KeyboardHook hook;
        private readonly HarfModel model;
        private readonly Dictation dictation;
        private readonly System.Windows.Forms.Timer reloadTimer;
        private Icon currentIcon;
        private WelcomeWindow welcome;
        private SettingsWindow settings;
        private Exception windowsProblem;

        public TrayApp()
        {
            // The windows are extra: if they can't load, Harf still converts typing from the tray.
            try
            {
                Theme.Init();
                System.Windows.Application.Current.DispatcherUnhandledException += (s, e) =>
                {
                    e.Handled = true;
                    ShowError(L.T("error.generic"), e.Exception);
                };
            }
            catch (Exception ex)
            {
                windowsProblem = ex;
            }
            var ui = new WindowsFormsSynchronizationContext();
            SynchronizationContext.SetSynchronizationContext(ui);

            menu = new ContextMenuStrip();
            menu.Opening += (s, e) =>
            {
                BuildMenu();
                e.Cancel = false;
            };
            tray = new NotifyIcon { ContextMenuStrip = menu };
            tray.MouseClick += (s, e) =>
            {
                if (e.Button == MouseButtons.Left) model.Toggle();
            };
            // A double-click opens Settings. Its first click already switched Harf, so switch it back.
            tray.MouseDoubleClick += (s, e) =>
            {
                if (e.Button != MouseButtons.Left) return;
                model.Toggle();
                ShowSettings(null);
            };

            hook = new KeyboardHook(ui);
            model = new HarfModel(hook);
            dictation = new Dictation(ui);
            DictationBar bar = null;
            if (windowsProblem == null)
            {
                try { bar = new DictationBar(); } catch (Exception) { }
            }
            model.AttachDictation(dictation, bar);
            dictation.Problem += message =>
                MessageBox.Show(message, "Harf", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            model.Changed += UpdateIcon;
            hook.Toggle += model.Toggle;
            // While Settings is in front, keys are left alone so rules can be typed in plain Latin.
            hook.IsSuspended = () => settings != null && settings.IsInFront;

            try
            {
                model.LoadRules();
            }
            catch (Exception ex)
            {
                model.UseBuiltInRules();
                ShowError(L.T("error.readBuiltIn"), ex);
            }

            bool firstRun = Settings.ActiveProfile == null && Settings.LastProfile == null;
            if (firstRun) Settings.ActiveProfile = model.Profiles[0].Id;

            hook.Start();
            model.Apply();
            tray.Visible = true;

            reloadTimer = new System.Windows.Forms.Timer { Interval = 2000 };
            reloadTimer.Tick += (s, e) =>
            {
                if (model.Store.FileChanged) ReloadRules();
            };
            reloadTimer.Start();

            if (!hook.IsRunning)
            {
                ShowError(L.T("win.error.hook"), new System.ComponentModel.Win32Exception());
            }
            else if (!Settings.DidShowWelcome)
            {
                ShowWelcome();
            }
        }

        private void UpdateIcon()
        {
            var profile = model.Active;
            string text, tip;
            Color color;
            if (!hook.IsRunning)
            {
                text = "!";
                color = BadgeIcon.Problem;
                tip = L.T("win.tray.problem");
            }
            else if (profile != null)
            {
                text = profile.Badge;
                color = BadgeIcon.On;
                tip = L.T("win.tray.on", profile.Name);
            }
            else
            {
                text = "EN";
                color = BadgeIcon.Off;
                tip = L.T("win.tray.off");
            }
            var old = currentIcon;
            currentIcon = BadgeIcon.Create(text, color);
            tray.Icon = currentIcon;
            old?.Dispose();
            tray.Text = tip.Length > 63 ? tip.Substring(0, 63) : tip; // Windows limit
        }

        // MARK: Menu

        private void BuildMenu()
        {
            foreach (var item in menu.Items.Cast<ToolStripItem>().ToList()) item.Dispose();
            menu.Items.Clear();

            if (!hook.IsRunning)
            {
                menu.Items.Add(Note(L.T("win.menu.hookFailed")));
                menu.Items.Add(new ToolStripSeparator());
            }

            var active = model.ActiveId;
            menu.Items.Add(new ToolStripMenuItem(L.T("menu.off"), null, (s, e) => model.Select(null))
            {
                Checked = active == null,
            });
            foreach (var profile in model.Profiles)
            {
                var id = profile.Id;
                menu.Items.Add(new ToolStripMenuItem($"{profile.Name}   {profile.Badge}", null, (s, e) => model.Select(id))
                {
                    Checked = id == active,
                });
            }

            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(Note(L.T("win.menu.hint")));
            if (model.DictationOn && Dictation.Supported) menu.Items.Add(Note(L.T("win.menu.dictationHint")));

            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(DictationMenu());

            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(L.T("menu.editRules"), null, (s, e) => ShowSettings(model.ActiveId ?? model.Profiles.FirstOrDefault()?.Id));
            menu.Items.Add(L.T("common.settings"), null, (s, e) => ShowSettings(null));

            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(L.T("menu.quit"), null, (s, e) => Quit());
        }

        private static ToolStripMenuItem Note(string text) => new ToolStripMenuItem(text) { Enabled = false };

        /// Dictation: which language (or detect it), how Uzbek is written, or off.
        private ToolStripMenuItem DictationMenu()
        {
            var root = new ToolStripMenuItem(L.T("dictation.title"));
            if (!Dictation.Supported)
            {
                root.DropDownItems.Add(Note(L.T("win.dictation.unavailable")));
                return root;
            }
            void Language(DictationLanguage language, string key) =>
                root.DropDownItems.Add(new ToolStripMenuItem(L.T(key), null, (s, e) =>
                {
                    model.DictationLanguage = language;
                    model.DictationOn = true;
                }) { Checked = model.DictationOn && model.DictationLanguage == language });
            Language(DictationLanguage.Automatic, "dictation.automatic");
            Language(DictationLanguage.Uzbek, "dictation.uzbek");
            Language(DictationLanguage.English, "dictation.english");
            Language(DictationLanguage.Russian, "dictation.russian");
            root.DropDownItems.Add(new ToolStripSeparator());
            root.DropDownItems.Add(Note(L.T("dictation.alphabet")));
            void Alphabet(UzbekAlphabet alphabet, string key) =>
                root.DropDownItems.Add(new ToolStripMenuItem("    " + L.T(key), null, (s, e) => model.UzbekAlphabet = alphabet)
                {
                    Checked = model.UzbekAlphabet == alphabet,
                });
            Alphabet(UzbekAlphabet.Latin, "dictation.latin");
            Alphabet(UzbekAlphabet.Cyrillic, "dictation.cyrillic");
            Alphabet(UzbekAlphabet.New, "dictation.newAlphabet");
            root.DropDownItems.Add(new ToolStripSeparator());
            root.DropDownItems.Add(new ToolStripMenuItem(L.T("dictation.off"), null, (s, e) => model.DictationOn = false)
            {
                Checked = !model.DictationOn,
            });
            return root;
        }

        // MARK: Windows

        private void ShowWelcome() => OpenWindow(() =>
        {
            if (welcome == null)
            {
                welcome = new WelcomeWindow(model, () => ShowSettings(null));
                welcome.Closed += (s, e) =>
                {
                    welcome = null;
                    Settings.DidShowWelcome = true;
                };
            }
            Present(welcome);
        });

        /// Opens Settings at a page: null keeps the current one; "general", "about" or an alphabet's id.
        private void ShowSettings(string page) => OpenWindow(() =>
        {
            if (settings == null)
            {
                settings = new SettingsWindow(model, ShowWelcome);
                settings.Closed += (s, e) => settings = null;
            }
            if (page != null) settings.ShowPage(page);
            Present(settings);
        });

        private void OpenWindow(Action open)
        {
            if (windowsProblem != null)
            {
                ShowError(L.T("win.error.windows"), windowsProblem);
                return;
            }
            try
            {
                open();
            }
            catch (Exception ex)
            {
                ShowError(L.T("win.error.window"), ex);
            }
        }

        private static void Present(System.Windows.Window window)
        {
            window.Show();
            if (window.WindowState == System.Windows.WindowState.Minimized) window.WindowState = System.Windows.WindowState.Normal;
            window.Activate();
        }

        // MARK: Rules file

        private void ReloadRules()
        {
            try
            {
                model.LoadRules();
            }
            catch (Exception ex)
            {
                ShowError(L.T("error.readKept"), ex);
            }
        }

        private void Quit()
        {
            reloadTimer.Stop();
            dictation.Dispose();
            welcome?.Close();
            settings?.Close();
            hook.Dispose();
            tray.Visible = false;
            tray.Dispose();
            currentIcon?.Dispose();
            ExitThread();
        }

        private static void ShowError(string title, Exception ex)
        {
            MessageBox.Show(title + "\n\n" + ex.Message, "Harf", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }
}
