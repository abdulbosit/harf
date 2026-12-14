using System;
using System.Windows;
using System.Windows.Controls;

namespace Harf
{
    public partial class AboutPage : UserControl
    {
        private readonly Action showWelcome;

        internal AboutPage(Action showWelcome)
        {
            this.showWelcome = showWelcome;
            InitializeComponent();
            Icon.Source = Visuals.AppIcon();
            Refresh();
        }

        internal void Refresh()
        {
            var version = typeof(AboutPage).Assembly.GetName().Version;
            Version.Text = L.T("about.version", $"{version.Major}.{version.Minor}.{version.Build}");
        }

        private void ShowWelcome(object sender, RoutedEventArgs e) => showWelcome();
    }
}
