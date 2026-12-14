using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;

namespace Harf
{
    /// One alphabet: a test box, and its rules drawn as keys you click to change.
    public partial class AlphabetPage : UserControl
    {
        private readonly HarfModel model;
        internal string ProfileId { get; }

        internal AlphabetPage(HarfModel model, string profileId)
        {
            this.model = model;
            ProfileId = profileId;
            InitializeComponent();
            TestBox.Text = Samples.Words;
        }

        private Profile Profile => model.Find(ProfileId);

        internal void Refresh()
        {
            var profile = Profile;
            if (profile == null) return;
            BadgeHost.Content = Visuals.BadgeChip(profile.Badge, 46);
            TitleText.Text = profile.Name;
            int count = profile.RuleCount();
            CountText.Text = L.Plural("alphabet.ruleCount", count);
            bool inUse = model.ActiveId == profile.Id;
            InUseText.Visibility = inUse ? Visibility.Visible : Visibility.Collapsed;
            UseButton.Visibility = inUse ? Visibility.Collapsed : Visibility.Visible;
            var original = model.Original(profile.Id);
            RestoreButton.Visibility = original != null ? Visibility.Visible : Visibility.Collapsed;
            RestoreButton.IsEnabled = original != null && !original.SameAs(profile);
            UpdateTest();
            BuildSections();
        }

        private void UpdateTest()
        {
            var profile = Profile;
            if (profile == null) return;
            var result = Samples.Convert(TestBox.Text, profile);
            TestResult.Text = result.Length == 0 ? " " : result;
        }

        private void TestChanged(object sender, TextChangedEventArgs e) => UpdateTest();
        private void SearchChanged(object sender, TextChangedEventArgs e) => BuildSections();

        private void BuildSections()
        {
            var profile = Profile;
            if (profile == null) return;
            var query = Transliterator.Normalize(SearchBox.Text.Trim());
            List<RuleItem> Matching(List<RuleItem> items) => query.Length == 0
                ? items
                : items.Where(r => r.Key.Contains(query) || r.Value.ToLowerInvariant().Contains(query)).ToList();

            var anywhere = Matching(profile.Items(RulePlace.Anywhere));
            var vowels = string.Join(" ", (profile.Vowels ?? "").Select(c => c.ToString()));
            var sections = new[]
            {
                (L.T("alphabet.combos"), L.T("alphabet.combos.note"), anywhere.Where(r => r.Key.Length > 1).ToList()),
                (L.T("alphabet.single"), L.T("alphabet.single.note"), anywhere.Where(r => r.Key.Length == 1).ToList()),
                (L.T("alphabet.wordStart"), L.T("alphabet.wordStart.note"), Matching(profile.Items(RulePlace.WordStart))),
                (L.T("alphabet.afterVowel"), L.T("alphabet.afterVowel.note", vowels), Matching(profile.Items(RulePlace.AfterVowel))),
            }.Where(s => s.Item3.Count > 0).ToList();

            Sections.Children.Clear();
            foreach (var (title, note, items) in sections)
            {
                Sections.Children.Add(new TextBlock { Text = title, FontSize = 15, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 18, 0, 0) });
                var noteText = new TextBlock { Text = note, Margin = new Thickness(0, 2, 0, 12), TextWrapping = TextWrapping.Wrap };
                noteText.SetResourceReference(TextBlock.ForegroundProperty, "SubtleText");
                Sections.Children.Add(noteText);
                var keys = new WrapPanel();
                foreach (var item in items)
                {
                    var rule = item;
                    keys.Children.Add(Visuals.RuleKey(rule.Key, rule.Value, () => Edit(rule)));
                }
                Sections.Children.Add(keys);
            }
            EmptyText.Text = query.Length == 0 ? L.T("alphabet.empty") : L.T("alphabet.noMatch", SearchBox.Text.Trim());
            EmptyText.Visibility = sections.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        }

        // MARK: Editing

        private void AddRule(object sender, RoutedEventArgs e) => Edit(null);

        private void Edit(RuleItem item)
        {
            var profile = Profile;
            if (profile == null) return;
            var editor = new RuleEditorWindow(profile, item, Save, Delete) { Owner = Window.GetWindow(this) };
            editor.ShowDialog();
        }

        /// Returns a message to show in the editor, or null when the rule was saved.
        private string Save(RuleItem original, string typed, string result, RulePlace place)
        {
            var profile = Profile;
            if (profile == null) return L.T("alphabet.missing");
            var key = Transliterator.Normalize((typed ?? "").Trim());
            var value = (result ?? "").Trim().ToLowerInvariant();
            if (key.Length == 0) return L.T("rule.needKey");
            if (key.Any(char.IsWhiteSpace)) return L.T("rule.noSpaces");
            if (value.Length == 0) return L.T("rule.needValue");

            var updated = profile.Copy();
            if (original != null)
            {
                var old = updated.Table(original.Place);
                old.Remove(original.Key);
            }
            var table = updated.Table(place);
            if (table.TryGetValue(key, out var existing))
                return L.T("rule.exists", key, existing);
            table[key] = value;
            updated.SetTable(place, table);
            return Store(updated);
        }

        private string Delete(RuleItem item)
        {
            var profile = Profile;
            if (profile == null) return null;
            var updated = profile.Copy();
            updated.Table(item.Place).Remove(item.Key);
            return Store(updated);
        }

        private string Store(Profile updated)
        {
            try
            {
                model.Update(updated);
                return null;
            }
            catch (Exception ex)
            {
                return L.T("alphabet.saveError") + ": " + ex.Message;
            }
        }

        private void UseAlphabet(object sender, RoutedEventArgs e) => model.Select(ProfileId);

        private void RestoreOriginal(object sender, RoutedEventArgs e)
        {
            var profile = Profile;
            if (profile == null) return;
            var answer = MessageBox.Show(Window.GetWindow(this), L.T("alphabet.restore.body"),
                L.T("alphabet.restore.title", profile.Name), MessageBoxButton.OKCancel, MessageBoxImage.Question, MessageBoxResult.Cancel);
            if (answer != MessageBoxResult.OK) return;
            try
            {
                model.RestoreOriginal(profile.Id);
            }
            catch (Exception ex)
            {
                MessageBox.Show(Window.GetWindow(this), L.T("alphabet.saveError") + "\n\n" + ex.Message, "Harf", MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }
    }
}
