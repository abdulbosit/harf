// Harf's own words (menus, windows, messages) in each language, from shared/strings.json.
// Port of mac/Sources/Strings.swift: both apps read the same file.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;

namespace Harf
{
    public sealed class StringTable
    {
        /// A language Harf's menus and windows can be shown in.
        public sealed class Language
        {
            public string Id = "";
            /// Its own name for itself: Oʻzbekcha, Ўзбекча, Русский, English.
            public string Name = "";
        }

        public readonly List<Language> Languages = new List<Language>();
        public readonly Dictionary<string, Dictionary<string, string>> Entries =
            new Dictionary<string, Dictionary<string, string>>(StringComparer.Ordinal);
        /// "mac" or "win": a value for "ru@win" replaces "ru" on Windows.
        public readonly string Platform;

        public StringTable(string json, string platform)
        {
            Platform = platform;
            var root = (Dictionary<string, object>)MiniJson.Parse(json);
            foreach (var item in (List<object>)root["languages"])
            {
                var language = (Dictionary<string, object>)item;
                Languages.Add(new Language { Id = (string)language["id"], Name = (string)language["name"] });
            }
            foreach (var entry in (Dictionary<string, object>)root["strings"])
            {
                Entries[entry.Key] = ((Dictionary<string, object>)entry.Value)
                    .ToDictionary(x => x.Key, x => (string)x.Value, StringComparer.Ordinal);
            }
        }

        public bool Supports(string id) => id != null && Languages.Any(l => l.Id == id);

        /// The text for a key as written in the file, before {0} is filled in.
        public string Text(string key, string language)
        {
            if (!Entries.TryGetValue(key, out var entry)) return key;
            if (entry.TryGetValue(language + "@" + Platform, out var text) || entry.TryGetValue(language, out text)
                || entry.TryGetValue("en@" + Platform, out text) || entry.TryGetValue("en", out text)) return text;
            return key;
        }

        /// A counted phrase: "1 rule", "5 rules", «3 правила».
        public string Plural(string key, string language, long count)
        {
            var forms = Text(key, language).Split('|');
            return Format(forms[Math.Min(PluralForm(count, language), forms.Length - 1)], count);
        }

        /// Which "|"-separated form a count takes: English one|other, Russian one|few|many, Uzbek a single form.
        public static int PluralForm(long count, string language)
        {
            long n = Math.Abs(count);
            switch (language)
            {
                case "en":
                    return n == 1 ? 0 : 1;
                case "ru":
                    if (n % 10 == 1 && n % 100 != 11) return 0;
                    if (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) return 1;
                    return 2;
                default:
                    return 0;
            }
        }

        public static int PluralFormCount(string language) => language == "en" ? 2 : language == "ru" ? 3 : 1;

        private static readonly Regex Placeholder = new Regex(@"\{(\d+)\}");

        /// Replaces {0}, {1}… in one pass, so a value that itself contains "{1}" is left alone.
        public static string Format(string template, params object[] args)
        {
            if (args == null || args.Length == 0) return template;
            return Placeholder.Replace(template, match =>
            {
                return int.TryParse(match.Groups[1].Value, out int index) && index < args.Length
                    ? Convert.ToString(args[index], CultureInfo.InvariantCulture)
                    : match.Value;
            });
        }

        /// The numbers of the placeholders in a text, for checking translations against each other.
        public static SortedSet<int> Placeholders(string text) =>
            new SortedSet<int>(Placeholder.Matches(text).Cast<Match>().Select(m => int.Parse(m.Groups[1].Value)));

        /// The language to start in, from the system's list (like "en-US", "uz-Cyrl-UZ").
        /// Uzbek anywhere in the list wins: Uzbek speakers usually have English or Russian first.
        /// Otherwise the first of Russian and English.
        public static string Match(IEnumerable<string> systemLanguages)
        {
            var all = systemLanguages.Select(x => (x ?? "").ToLowerInvariant()).ToList();
            var uzbek = all.FirstOrDefault(x => x.StartsWith("uz", StringComparison.Ordinal));
            if (uzbek != null) return uzbek.Contains("cyrl") ? "uz-Cyrl" : "uz-Latn";
            foreach (var language in all)
            {
                if (language.StartsWith("ru", StringComparison.Ordinal)) return "ru";
                if (language.StartsWith("en", StringComparison.Ordinal)) return "en";
            }
            return "en";
        }
    }
}
