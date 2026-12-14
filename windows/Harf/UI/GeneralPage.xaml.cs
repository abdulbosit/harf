using System;
using System.Diagnostics;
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
        }

        internal void Refresh()
        {
            StartupSwitch.IsChecked = model.StartWithWindows;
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
