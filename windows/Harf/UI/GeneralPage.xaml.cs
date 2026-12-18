using System;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;

namespace Harf
{
    public partial class GeneralPage : UserControl
    {
        private readonly HarfModel model;

        internal GeneralPage(HarfModel model)
        {
            this.model = model;
            InitializeComponent();
            Visuals.AddLanguageOptions(Languages, model, "settings-language", null, new Thickness(0, 0, 26, 6));
            AddOptions(DictationLanguages, "dictation-language", new[]
            {
                (DictationLanguage.Automatic, "dictation.automatic"), (DictationLanguage.Uzbek, "dictation.uzbek"),
                (DictationLanguage.English, "dictation.english"), (DictationLanguage.Russian, "dictation.russian"),
            }, language => model.DictationLanguage = language);
            AddOptions(DictationAlphabets, "dictation-alphabet", new[]
            {
                (UzbekAlphabet.Latin, "dictation.latin"), (UzbekAlphabet.Cyrillic, "dictation.cyrillic"),
                (UzbekAlphabet.New, "dictation.newAlphabet"),
            }, alphabet => model.UzbekAlphabet = alphabet);
        }

        /// One pill per choice; Refresh keeps the choice current.
        private static void AddOptions<T>(Panel panel, string group, (T value, string key)[] options, Action<T> pick)
        {
            foreach (var (value, key) in options)
            {
                var option = new RadioButton { GroupName = group, Tag = value, Margin = new Thickness(0, 0, 8, 6) };
                option.SetResourceReference(ContentProperty, key);
                option.SetResourceReference(StyleProperty, "LanguagePill");
                option.Checked += (s, e) => pick(value);
                panel.Children.Add(option);
            }
        }

        private static void Select<T>(Panel panel, T value)
        {
            foreach (var option in panel.Children.OfType<RadioButton>())
                if (Equals(option.Tag, value) && option.IsChecked != true) option.IsChecked = true;
        }

        internal void Refresh()
        {
            StartupSwitch.IsChecked = model.StartWithWindows;
            bool canDictate = Dictation.Supported;
            DictationSwitch.IsEnabled = canDictate;
            DictationSwitch.IsChecked = canDictate && model.DictationOn;
            DictationOptions.IsEnabled = canDictate && model.DictationOn;
            Select(DictationLanguages, model.DictationLanguage);
            Select(DictationAlphabets, model.UzbekAlphabet);
            Visuals.KeySentence(HoldSentence, "win.dictation.holdKey");
            Visuals.KeySentence(HandsFreeSentence, "win.dictation.handsFreeKey");
            DictationNote.Text = canDictate ? L.T("win.dictation.micNote") : L.T("win.dictation.unavailable");
            ToggleKeyHost.Content = Visuals.Keycap(L.T("win.key.rightCtrl"), 24);

            Visuals.SyncLanguageOptions(Languages);

            Choices.Children.Clear();
            Choices.Children.Add(Choice(null, L.T("settings.englishOff"), null, null));
            foreach (var profile in model.Profiles)
                Choices.Children.Add(Choice(profile.Id, profile.Name, profile.Badge, Samples.Convert(Samples.Words, profile)));
        }

        private RadioButton Choice(string id, string name, string badge, string sample)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal };
            var chip = badge != null ? Visuals.BadgeChip(badge, 26) : Visuals.BadgeChip("EN", 26);
            if (badge == null) chip.SetResourceReference(Border.BackgroundProperty, "ScrollThumb");
            row.Children.Add(new Border { Width = 44, Child = chip });
            var text = new StackPanel { Margin = new Thickness(10, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            text.Children.Add(new TextBlock { Text = name, FontWeight = FontWeights.SemiBold });
            if (sample != null)
            {
                var line = new TextBlock { Text = sample, FontSize = 15, Margin = new Thickness(0, 1, 0, 0) };
                line.SetResourceReference(TextBlock.ForegroundProperty, "Ink");
                text.Children.Add(line);
            }
            row.Children.Add(text);

            var card = new RadioButton { Content = row, GroupName = "general-alphabet", IsChecked = id == model.ActiveId };
            card.SetResourceReference(StyleProperty, "ChoiceCard");
            card.Margin = new Thickness(0, 0, 0, 4);
            card.Checked += (s, e) => { if (model.ActiveId != id) model.Select(id); };
            return card;
        }

        private void DictationChanged(object sender, RoutedEventArgs e) => model.DictationOn = DictationSwitch.IsChecked == true;

        private void StartupChanged(object sender, RoutedEventArgs e)
        {
            try
            {
                model.StartWithWindows = StartupSwitch.IsChecked == true;
            }
            catch (Exception ex)
            {
                StartupSwitch.IsChecked = model.StartWithWindows;
                MessageBox.Show(Window.GetWindow(this), L.T("win.startup.error") + "\n\n" + ex.Message, "Harf",
                                MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        private void OpenTaskbarSettings(object sender, RoutedEventArgs e)
        {
            try { Process.Start("ms-settings:taskbar"); } catch (Exception) { }
        }

        private void ShowRulesFile(object sender, RoutedEventArgs e) =>
            Process.Start("explorer.exe", "/select,\"" + model.Store.Path + "\"");

        // Notepad, because it never "smart"-replaces quotes in the JSON.
        private void OpenRulesFile(object sender, RoutedEventArgs e) =>
            Process.Start("notepad.exe", "\"" + model.Store.Path + "\"");
    }
}
