using System;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;

namespace Harf
{
    /// First launch: choose an alphabet, try it, keep the tray icon in reach.
    /// Port of mac/Sources/WelcomeView.swift (Windows needs no permission step).
    public partial class WelcomeWindow : Window
    {
        private enum Step { Choose, Try, Handy }
        private static readonly string[] StepTitles = { "welcome.step.alphabet", "welcome.step.try", "win.welcome.step.handy" };
        private const string DemoWord = "o'zbekcha";
        private static readonly FontFamily Icons = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets");

        private readonly HarfModel model;
        private readonly Action openSettings;
        private readonly DispatcherTimer demoTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(170) };
        private readonly Action onModelChanged;
        private Step step = Step.Choose;
        private int typed;
        private string demoProfileId;

        internal WelcomeWindow(HarfModel model, Action openSettings)
        {
            this.model = model;
            this.openSettings = openSettings;
            InitializeComponent();
            Theme.Prepare(this);

            foreach (var ch in DemoWord) DemoKeys.Children.Add(WithMargin(Visuals.Keycap(ch.ToString(), 34), 0, 0, 7, 0));
            Visuals.AddLanguageOptions(LanguageBar, model, "welcome-language", "LanguagePill", new Thickness(0));
            BuildTaskbarPicture();

            demoTimer.Tick += (s, e) => AdvanceDemo();
            // Refresh after the click that changed things has finished, not in the middle of it.
            onModelChanged = () => Dispatcher.BeginInvoke(new Action(Refresh));
            model.Changed += onModelChanged;
            Closed += (s, e) =>
            {
                model.Changed -= onModelChanged;
                demoTimer.Stop();
            };
            Refresh();
        }

        /// Redraws everything built in code: after an alphabet, setting or language change.
        private void Refresh()
        {
            Visuals.SyncLanguageOptions(LanguageBar);
            BuildChoices();
            BuildCombos();
            DrawStep();
            Visuals.KeySentence(ToggleHint, "win.try.toggleHint");
            StartupSwitch.IsChecked = model.StartWithWindows;
            TryHint.Text = L.T(model.Active == null ? "win.try.off" : "welcome.try.body");
            var profileId = model.Active?.Id ?? model.Profiles.FirstOrDefault()?.Id;
            if (profileId != demoProfileId)
            {
                demoProfileId = profileId;
                PlayDemo();
            }
        }

        // MARK: The typing demo

        private void PlayDemo()
        {
            demoTimer.Stop();
            if (!SystemParameters.ClientAreaAnimation)
            {
                typed = DemoWord.Length;
                DrawDemo();
                return;
            }
            typed = 0;
            DrawDemo();
            demoTimer.Start();
        }

        private void AdvanceDemo()
        {
            typed++;
            DrawDemo();
            if (typed >= DemoWord.Length) demoTimer.Stop();
        }

        private void DrawDemo()
        {
            for (int i = 0; i < DemoKeys.Children.Count; i++)
                DemoKeys.Children[i].Opacity = i < typed ? 1 : 0.25;
            var profile = model.Find(demoProfileId);
            var raw = DemoWord.Substring(0, Math.Min(typed, DemoWord.Length));
            var output = profile != null ? Samples.Convert(raw, profile) : raw;
            DemoOutput.Text = output.Length == 0 ? " " : output;
        }

        // MARK: Steps

        private void ShowStep(Step next)
        {
            step = next;
            DrawStep();
            if (step == Step.Try) Dispatcher.BeginInvoke(new Action(() => TryBox.Focus()), DispatcherPriority.Input);
        }

        private void DrawStep()
        {
            ChooseStep.Visibility = step == Step.Choose ? Visibility.Visible : Visibility.Collapsed;
            TryStep.Visibility = step == Step.Try ? Visibility.Visible : Visibility.Collapsed;
            HandyStep.Visibility = step == Step.Handy ? Visibility.Visible : Visibility.Collapsed;
            BackButton.Visibility = step == Step.Choose ? Visibility.Hidden : Visibility.Visible;
            SettingsButton.Visibility = step == Step.Handy ? Visibility.Visible : Visibility.Collapsed;
            NextButton.Content = L.T(step == Step.Handy ? "common.done" : "common.continue");
            BuildStepBar();
        }

        private void Next(object sender, RoutedEventArgs e)
        {
            if (step == Step.Handy)
            {
                Settings.DidShowWelcome = true;
                Close();
            }
            else
            {
                ShowStep(step + 1);
            }
        }

        private void Back(object sender, RoutedEventArgs e)
        {
            if (step != Step.Choose) ShowStep(step - 1);
        }

        private void OpenSettings(object sender, RoutedEventArgs e)
        {
            Settings.DidShowWelcome = true;
            Close();
            openSettings();
        }

        private void OpenTaskbarSettings(object sender, RoutedEventArgs e)
        {
            try { Process.Start("ms-settings:taskbar"); } catch (Exception) { }
        }

        private void StartupChanged(object sender, RoutedEventArgs e)
        {
            try
            {
                model.StartWithWindows = StartupSwitch.IsChecked == true;
            }
            catch (Exception ex)
            {
                StartupSwitch.IsChecked = model.StartWithWindows;
                MessageBox.Show(this, L.T("win.startup.error") + "\n\n" + ex.Message, "Harf", MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        // MARK: Pieces

        private void BuildStepBar()
        {
            StepBar.Children.Clear();
            for (int i = 0; i < StepTitles.Length; i++)
            {
                bool current = i == (int)step, done = i < (int)step;
                var circle = new Border
                {
                    Width = 22,
                    Height = 22,
                    CornerRadius = new CornerRadius(11),
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = new TextBlock
                    {
                        Text = done ? "\uE73E" : (i + 1).ToString(),
                        FontSize = done ? 10 : 12,
                        FontWeight = FontWeights.Bold,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center,
                    },
                };
                if (done) ((TextBlock)circle.Child).FontFamily = Icons;
                if (current || done)
                {
                    circle.SetResourceReference(Border.BackgroundProperty, "Accent");
                    ((TextBlock)circle.Child).SetResourceReference(TextBlock.ForegroundProperty, "AccentText");
                }
                else
                {
                    circle.SetResourceReference(Border.BackgroundProperty, "NavSelected");
                    ((TextBlock)circle.Child).SetResourceReference(TextBlock.ForegroundProperty, "SubtleText");
                }

                var title = new TextBlock
                {
                    Text = L.T(StepTitles[i]),
                    FontSize = 13,
                    FontWeight = current ? FontWeights.SemiBold : FontWeights.Normal,
                    Margin = new Thickness(8, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center,
                };
                title.SetResourceReference(TextBlock.ForegroundProperty, current ? "Text" : "SubtleText");
                StepBar.Children.Add(circle);
                StepBar.Children.Add(title);
                if (i < StepTitles.Length - 1)
                {
                    var line = new Border { Width = 28, Height = 1, Margin = new Thickness(12, 0, 12, 0), VerticalAlignment = VerticalAlignment.Center };
                    line.SetResourceReference(Border.BackgroundProperty, "ControlBorder");
                    StepBar.Children.Add(line);
                }
            }
        }

        private void BuildChoices()
        {
            Choices.Children.Clear();
            foreach (var profile in model.Profiles)
            {
                var id = profile.Id;
                var text = new StackPanel { Margin = new Thickness(14, 0, 0, 0) };
                text.Children.Add(new TextBlock { Text = profile.Name, FontWeight = FontWeights.SemiBold });
                var sample = new TextBlock { Text = Samples.Convert(Samples.Words, profile), FontSize = 17, Margin = new Thickness(0, 2, 0, 0) };
                sample.SetResourceReference(TextBlock.ForegroundProperty, "Ink");
                text.Children.Add(sample);

                var content = new StackPanel { Orientation = Orientation.Horizontal };
                var chip = Visuals.BadgeChip(profile.Badge, 30);
                content.Children.Add(new Border { Width = 48, Child = chip });
                content.Children.Add(text);

                var card = new RadioButton
                {
                    Content = content,
                    GroupName = "welcome-alphabet",
                    IsChecked = profile.Id == model.ActiveId,
                };
                card.SetResourceReference(StyleProperty, "ChoiceCard");
                card.Checked += (s, e) => { if (model.ActiveId != id) model.Select(id); };
                Choices.Children.Add(card);
            }
        }

        private void BuildCombos()
        {
            TryCombos.Children.Clear();
            var profile = model.Active;
            if (profile == null) return;
            // The everyday combinations: ones that start with a letter (sh, ch, o', ya…).
            foreach (var rule in profile.Items(RulePlace.Anywhere).Where(r => r.Key.Length > 1 && char.IsLetter(r.Key[0])).Take(9))
                TryCombos.Children.Add(Visuals.StaticRuleKey(rule.Key, rule.Value, 52, 50));
        }

        private void BuildTaskbarPicture()
        {
            TextBlock Light(string text, double size = 13) => new TextBlock
            {
                Text = text,
                FontSize = size,
                Foreground = Brushes.White,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 14, 0),
            };
            var chevron = Light("\uE70E", 12);
            chevron.FontFamily = Icons;
            TaskbarPicture.Children.Add(chevron);
            var badge = Visuals.BadgeChip(model.Active?.Badge ?? "ЎЗ", 22);
            badge.Margin = new Thickness(0, 0, 14, 0);
            TaskbarPicture.Children.Add(badge);
            TaskbarPicture.Children.Add(Light("ENG", 12));
            var clock = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            clock.Children.Add(new TextBlock { Text = DateTime.Now.ToString("HH:mm"), Foreground = Brushes.White, FontSize = 12, HorizontalAlignment = HorizontalAlignment.Right });
            clock.Children.Add(new TextBlock { Text = DateTime.Now.ToString("dd.MM.yyyy"), Foreground = Brushes.White, FontSize = 12, HorizontalAlignment = HorizontalAlignment.Right });
            TaskbarPicture.Children.Add(clock);
        }

        private static FrameworkElement WithMargin(FrameworkElement e, double l, double t, double r, double b)
        {
            e.Margin = new Thickness(l, t, r, b);
            return e;
        }
    }
}
