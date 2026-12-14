using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

namespace Harf
{
    /// Add or change one rule. Nothing is saved until Save/Add: the page only hears the final result.
    public partial class RuleEditorWindow : Window
    {
        private readonly Profile profile;
        private readonly RuleItem original;
        private readonly Func<RuleItem, string, string, RulePlace, string> save;
        private readonly Func<RuleItem, string> delete;

        private const string CyrillicLetters = "абвгдеёжзийклмнопрстуфхцчшщъыьэюяўқғҳ";
        private static readonly string[] LatinMarks = { "ʻ", "ʼ", "oʻ", "gʻ", "ö", "ğ", "ş", "ç", "ü", "ı", "ñ", "ä" };

        internal RuleEditorWindow(Profile profile, RuleItem original,
                                  Func<RuleItem, string, string, RulePlace, string> save, Func<RuleItem, string> delete)
        {
            this.profile = profile;
            this.original = original;
            this.save = save;
            this.delete = delete;
            InitializeComponent();
            Theme.Prepare(this);

            Title = L.T(original == null ? "rule.new" : "rule.edit");
            Heading.Text = Title;
            SaveButton.Content = L.T(original == null ? "rule.addButton" : "rule.save");
            DeleteButton.Visibility = original == null ? Visibility.Collapsed : Visibility.Visible;
            CapitalsHint.Text = CapitalsExample();
            KeyBox.Text = original?.Key ?? "";
            ValueBox.Text = original?.Value ?? "";

            bool cyrillic = profile.Rules.Values.Any(v => v.Any(c => c >= 'Ѐ' && c <= 'ӿ'));
            ValueBox.Tag = cyrillic ? "ш" : "ş";
            foreach (var letter in cyrillic ? CyrillicLetters.Select(c => c.ToString()).ToArray() : LatinMarks)
            {
                var key = new Button
                {
                    Content = new TextBlock { Text = letter, FontSize = 13, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center },
                    Width = 28,
                    Height = 26,
                    Margin = new Thickness(0, 0, 5, 6),
                    ToolTip = L.T("rule.addLetter", letter),
                    Focusable = false,
                };
                key.SetResourceReference(StyleProperty, "KeyButton");
                key.Click += (s, e) =>
                {
                    ValueBox.Text += letter;
                    ValueBox.CaretIndex = ValueBox.Text.Length;
                };
                Palette.Children.Add(key);
            }

            bool vowels = profile.HasVowels();
            WhereLabel.Visibility = WherePanel.Visibility = vowels ? Visibility.Visible : Visibility.Collapsed;
            var place = original?.Place ?? RulePlace.Anywhere;
            AnywhereOption.IsChecked = place == RulePlace.Anywhere;
            WordStartOption.IsChecked = place == RulePlace.WordStart;
            AfterVowelOption.IsChecked = place == RulePlace.AfterVowel;

            UpdatePreview();
            Loaded += (s, e) => Dispatcher.BeginInvoke(new Action(() =>
            {
                var field = original == null ? KeyBox : ValueBox;
                field.Focus();
                field.SelectAll();
            }), DispatcherPriority.Input);
        }

        private RulePlace Place =>
            WordStartOption.IsChecked == true ? RulePlace.WordStart :
            AfterVowelOption.IsChecked == true ? RulePlace.AfterVowel : RulePlace.Anywhere;

        private void FieldChanged(object sender, TextChangedEventArgs e) => UpdatePreview();

        private void UpdatePreview()
        {
            if (PreviewHost == null) return;
            var typed = Transliterator.Normalize(KeyBox.Text.Trim());
            var result = ValueBox.Text.Trim().ToLowerInvariant();
            PreviewHost.Content = Visuals.StaticRuleKey(typed.Length == 0 ? " " : typed, result.Length == 0 ? "?" : result, 62, 58);
        }

        /// "Capitals follow automatically: Sh → Ш, SH → Ш." using this alphabet's own rules.
        private string CapitalsExample()
        {
            var key = profile.Items(RulePlace.Anywhere).FirstOrDefault(r => r.Key.Length >= 2 && r.Key.All(char.IsLetter))?.Key;
            if (key == null) return L.T("rule.capitals");
            var engine = new Transliterator(profile);
            var title = char.ToUpperInvariant(key[0]) + key.Substring(1);
            var upper = key.ToUpperInvariant();
            return L.T("rule.capitalsExample", title, engine.Convert(title), upper, engine.Convert(upper));
        }

        private void SaveRule(object sender, RoutedEventArgs e)
        {
            var problem = save(original, KeyBox.Text, ValueBox.Text, Place);
            if (problem == null)
            {
                DialogResult = true;
                return;
            }
            Message.Text = problem;
            Message.Visibility = Visibility.Visible;
        }

        private void DeleteRule(object sender, RoutedEventArgs e)
        {
            if (original == null) return;
            var problem = delete(original);
            if (problem == null)
            {
                DialogResult = true;
                return;
            }
            Message.Text = problem;
            Message.Visibility = Visibility.Visible;
        }
    }
}
