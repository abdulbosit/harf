using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Harf
{
    /// The keycaps and badges every window draws, built in code so the compiler checks them.
    internal static class Visuals
    {
        private static T Themed<T>(T element, DependencyProperty property, string key) where T : FrameworkElement
        {
            element.SetResourceReference(property, key);
            return element;
        }

        /// A small key with one legend, for writing key presses in text: [s] [h], [Right Ctrl].
        public static FrameworkElement Keycap(string label, double size = 24)
        {
            double radius = size * 0.24, depth = Math.Max(2, size * 0.1);
            var text = new TextBlock
            {
                Text = label,
                FontSize = size * 0.52,
                FontWeight = FontWeights.SemiBold,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(size * 0.3, 0, size * 0.3, size * 0.04),
            };
            Themed(text, TextBlock.ForegroundProperty, "Ink");
            var face = Themed(new Border { CornerRadius = new CornerRadius(radius), BorderThickness = new Thickness(1), Child = text, MinWidth = size, Height = size },
                              Border.BackgroundProperty, "KeyFace");
            face.SetResourceReference(Border.BorderBrushProperty, "KeyEdge");
            var side = Themed(new Border { CornerRadius = new CornerRadius(radius), Margin = new Thickness(0, depth, 0, -depth) },
                              Border.BackgroundProperty, "KeySide");
            var grid = new Grid { Margin = new Thickness(0, 0, 0, depth), VerticalAlignment = VerticalAlignment.Center };
            grid.Children.Add(side);
            grid.Children.Add(face);
            AutomationProperties.SetName(grid, label);
            return grid;
        }

        /// What goes on a rule key: the Latin you press in the corner, the letter you get in the middle.
        public static FrameworkElement RuleKeyFace(string typed, string result, double width = 66, double height = 62)
        {
            var grid = new Grid { Width = width, Height = height, Background = Brushes.Transparent };
            var legend = new TextBlock
            {
                Text = typed,
                FontSize = Math.Max(10, height * 0.19),
                FontWeight = FontWeights.SemiBold,
                Margin = new Thickness(width * 0.12, height * 0.08, 4, 0),
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Top,
                TextTrimming = TextTrimming.CharacterEllipsis,
            };
            Themed(legend, TextBlock.ForegroundProperty, "KeyLegend");
            var letter = new Viewbox
            {
                StretchDirection = StretchDirection.DownOnly,
                Margin = new Thickness(5, height * 0.24, 5, height * 0.06),
                Child = Themed(new TextBlock
                {
                    Text = result,
                    FontSize = height * 0.44,
                    FontWeight = FontWeights.SemiBold,
                    TextAlignment = TextAlignment.Center,
                }, TextBlock.ForegroundProperty, "Ink"),
            };
            grid.Children.Add(legend);
            grid.Children.Add(letter);
            return grid;
        }

        /// Fills a text block with a sentence that has the toggle key drawn in it, wherever {0} falls
        /// in that language. The text still wraps, which a row of separate pieces would not.
        public static void KeySentence(TextBlock block, string key)
        {
            L.Around(key, out var before, out var after);
            block.Inlines.Clear();
            if (before.Length > 0) block.Inlines.Add(new Run(before));
            block.Inlines.Add(new InlineUIContainer(Keycap(L.T("win.key.rightCtrl"), 22)) { BaselineAlignment = BaselineAlignment.Center });
            if (after.Length > 0) block.Inlines.Add(new Run(after));
        }

        /// One radio button per language. Built once, so the keyboard focus stays on the choice
        /// when the window redraws in the new language; SyncLanguageOptions keeps the choice current.
        internal static void AddLanguageOptions(Panel panel, HarfModel model, string group, string style, Thickness margin)
        {
            foreach (var language in L.Languages)
            {
                var id = language.Id;
                var option = new RadioButton { Content = language.Name, GroupName = group, Tag = id, IsChecked = id == L.Language, Margin = margin };
                if (style != null) option.SetResourceReference(FrameworkElement.StyleProperty, style);
                option.Checked += (s, e) => { if (L.Language != id) model.SetLanguage(id); };
                panel.Children.Add(option);
            }
        }

        internal static void SyncLanguageOptions(Panel panel)
        {
            foreach (var option in panel.Children.OfType<RadioButton>())
                if ((string)option.Tag == L.Language) option.IsChecked = true;
        }

        /// A rule key you can click.
        public static Button RuleKey(string typed, string result, Action onClick, double width = 66, double height = 62)
        {
            var button = new Button
            {
                Content = RuleKeyFace(typed, result, width, height),
                Margin = new Thickness(0, 0, 10, 12),
                ToolTip = $"{typed} → {result}",
            };
            button.SetResourceReference(FrameworkElement.StyleProperty, "KeyButton");
            AutomationProperties.SetName(button, L.T("key.a11y", typed, result));
            if (onClick != null) button.Click += (s, e) => onClick();
            return button;
        }

        /// The same key, not clickable (welcome window, editor preview).
        public static FrameworkElement StaticRuleKey(string typed, string result, double width, double height)
        {
            var key = RuleKey(typed, result, null, width, height);
            key.IsHitTestVisible = false;
            key.Focusable = false;
            key.Margin = new Thickness(0, 0, 8, 6);
            key.ToolTip = null;
            return key;
        }

        /// The tray badge of an alphabet (ЎЗ, OʻZ, ÖZ) on the icon's gradient.
        public static FrameworkElement BadgeChip(string text, double height = 20)
        {
            var label = new TextBlock
            {
                Text = text,
                FontSize = height * 0.42,
                FontWeight = FontWeights.Bold,
                Foreground = Brushes.White,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(height * 0.16, 0, height * 0.16, 0),
            };
            var chip = Themed(new Border
            {
                CornerRadius = new CornerRadius(height * 0.24),
                MinWidth = height,
                Height = height,
                Child = label,
                VerticalAlignment = VerticalAlignment.Center,
            }, Border.BackgroundProperty, "HeroBrush");
            AutomationProperties.SetName(chip, text);
            return chip;
        }

        /// A Segoe MDL2 / Fluent symbol on a grey rounded square (sidebar icons).
        public static FrameworkElement Symbol(string glyph, double size = 20)
        {
            return new Border
            {
                Width = size,
                Height = size,
                CornerRadius = new CornerRadius(size * 0.24),
                Background = Theme.Brush("#7A7A7A"),
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = glyph,
                    FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets"),
                    FontSize = size * 0.6,
                    Foreground = Brushes.White,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                },
            };
        }

        /// The app icon at its largest size, from the .ico built into Harf.exe.
        public static ImageSource AppIcon()
        {
            try
            {
                using (var stream = typeof(Visuals).Assembly.GetManifestResourceStream("Harf.Harf.ico"))
                {
                    var decoder = new IconBitmapDecoder(stream, BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
                    return decoder.Frames.OrderByDescending(f => f.PixelWidth).First();
                }
            }
            catch (Exception)
            {
                return null;
            }
        }

        public static TextBlock Text(string text, string style = null, double? size = null)
        {
            var block = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap };
            if (style != null) block.SetResourceReference(FrameworkElement.StyleProperty, style);
            if (size.HasValue) block.FontSize = size.Value;
            return block;
        }
    }

    /// Sample text that shows how the alphabets differ.
    internal static class Samples
    {
        public const string Words = "o'g'il choy shahar";
        public static string Convert(string text, Profile profile) => new Transliterator(profile).Convert(text);
    }
}
