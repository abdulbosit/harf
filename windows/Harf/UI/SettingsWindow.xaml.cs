using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;

namespace Harf
{
    /// General settings, one page per alphabet (its rules as keys), and About.
    /// Port of mac/Sources/SettingsView.swift.
    public partial class SettingsWindow : Window
    {
        private const string GeneralPageId = "general";
        private const string AboutPageId = "about";

        private readonly HarfModel model;
        private readonly Action showWelcome;
        private readonly Action onModelChanged;
        private string pageId = GeneralPageId;
        private bool building;

        internal SettingsWindow(HarfModel model, Action showWelcome)
        {
            this.model = model;
            this.showWelcome = showWelcome;
            InitializeComponent();
            Theme.Prepare(this);
            AppIconImage.Source = Visuals.AppIcon();

            onModelChanged = () => Dispatcher.BeginInvoke(new Action(Refresh));
            model.Changed += onModelChanged;
            Closed += (s, e) => model.Changed -= onModelChanged;
            Refresh();
        }

        /// Opens a page: "general", "about", or an alphabet's id.
        internal void ShowPage(string id)
        {
            pageId = id ?? GeneralPageId;
            Refresh();
        }

        /// True while this window or one of its dialogs is in front (typing is left alone then).
        internal bool IsInFront => IsActive || OwnedWindows.Cast<Window>().Any(w => w.IsActive);

        private void Refresh()
        {
            building = true;
            Nav.Items.Clear();
            Nav.Items.Add(NavItem(GeneralPageId, L.T("settings.general"), Visuals.Symbol("\uE713")));
            var heading = new TextBlock { Text = L.T("settings.alphabets"), FontSize = 12, FontWeight = FontWeights.SemiBold, Margin = new Thickness(12, 14, 0, 4) };
            heading.SetResourceReference(TextBlock.ForegroundProperty, "SubtleText");
            Nav.Items.Add(new ListBoxItem { Content = heading, IsEnabled = false, Focusable = false });
            foreach (var profile in model.Profiles)
                Nav.Items.Add(NavItem(profile.Id, profile.Name, Visuals.BadgeChip(profile.Badge, 20)));
            Nav.Items.Add(new ListBoxItem { Content = new Border { Height = 10 }, IsEnabled = false, Focusable = false });
            var icon = new Image { Source = Visuals.AppIcon(), Width = 22, Height = 22 };
            Nav.Items.Add(NavItem(AboutPageId, L.T("settings.about"), icon));

            if (pageId != GeneralPageId && pageId != AboutPageId && model.Find(pageId) == null) pageId = GeneralPageId;
            Nav.SelectedItem = Nav.Items.OfType<ListBoxItem>().FirstOrDefault(i => (i.Tag as string) == pageId);
            building = false;
            ShowCurrentPage();
        }

        private ListBoxItem NavItem(string id, string title, FrameworkElement icon)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal };
            row.Children.Add(new Border { Width = 34, Child = icon, HorizontalAlignment = HorizontalAlignment.Left });
            row.Children.Add(new TextBlock { Text = title, VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis });
            return new ListBoxItem { Content = row, Tag = id };
        }

        private void NavChanged(object sender, SelectionChangedEventArgs e)
        {
            if (building || !(Nav.SelectedItem is ListBoxItem item) || !(item.Tag is string id)) return;
            pageId = id;
            ShowCurrentPage();
        }

        private void ShowCurrentPage()
        {
            // Keep the alphabet page (and what's typed in its test box) when only its rules changed.
            if (pageId == GeneralPageId)
            {
                if (!(PageHost.Content is GeneralPage general)) PageHost.Content = general = new GeneralPage(model);
                general.Refresh();
            }
            else if (pageId == AboutPageId)
            {
                if (!(PageHost.Content is AboutPage about)) PageHost.Content = about = new AboutPage(showWelcome);
                about.Refresh();
            }
            else
            {
                if (!(PageHost.Content is AlphabetPage page) || page.ProfileId != pageId)
                    PageHost.Content = page = new AlphabetPage(model, pageId);
                page.Refresh();
            }
        }
    }
}
