// Editing and saving rules. Port of the editing parts of mac/Sources/Engine.swift and ProfileStore.swift:
// both apps write profiles.json in exactly the same layout.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;

namespace Harf
{
    /// Where a rule applies.
    public enum RulePlace { Anywhere, WordStart, AfterVowel }

    /// One "you type -> you get" rule, as shown in the rules editor.
    public sealed class RuleItem
    {
        public RulePlace Place;
        public string Key = "";
        public string Value = "";
        public string Id => Place + ":" + Key;
    }

    public static class ProfileRules
    {
        public static Dictionary<string, string> Table(this Profile p, RulePlace place)
        {
            switch (place)
            {
                case RulePlace.WordStart: return p.WordStart ?? new Dictionary<string, string>();
                case RulePlace.AfterVowel: return p.AfterVowel ?? new Dictionary<string, string>();
                default: return p.Rules ?? new Dictionary<string, string>();
            }
        }

        public static void SetTable(this Profile p, RulePlace place, Dictionary<string, string> table)
        {
            switch (place)
            {
                case RulePlace.WordStart: p.WordStart = table; break;
                case RulePlace.AfterVowel: p.AfterVowel = table; break;
                default: p.Rules = table; break;
            }
        }

        /// Shortest keys first, then in order: a, b, …, ch, sh, …
        public static IEnumerable<KeyValuePair<string, string>> Sorted(Dictionary<string, string> d) =>
            d.OrderBy(x => x.Key.Length).ThenBy(x => x.Key, StringComparer.Ordinal);

        public static List<RuleItem> Items(this Profile p, RulePlace place) =>
            Sorted(p.Table(place)).Select(x => new RuleItem { Place = place, Key = x.Key, Value = x.Value }).ToList();

        public static int RuleCount(this Profile p) =>
            p.Table(RulePlace.Anywhere).Count + p.Table(RulePlace.WordStart).Count + p.Table(RulePlace.AfterVowel).Count;

        public static bool HasVowels(this Profile p) => !string.IsNullOrEmpty(p.Vowels);

        public static Profile Copy(this Profile p) => new Profile
        {
            Id = p.Id,
            Name = p.Name,
            Badge = p.Badge,
            Rules = new Dictionary<string, string>(p.Table(RulePlace.Anywhere)),
            WordStart = new Dictionary<string, string>(p.Table(RulePlace.WordStart)),
            AfterVowel = new Dictionary<string, string>(p.Table(RulePlace.AfterVowel)),
            Vowels = p.Vowels ?? "",
        };

        public static bool SameAs(this Profile a, Profile b)
        {
            bool Same(Dictionary<string, string> x, Dictionary<string, string> y) =>
                x.Count == y.Count && x.All(kv => y.TryGetValue(kv.Key, out var v) && v == kv.Value);
            return a.Id == b.Id && a.Name == b.Name && a.Badge == b.Badge && (a.Vowels ?? "") == (b.Vowels ?? "")
                && Same(a.Table(RulePlace.Anywhere), b.Table(RulePlace.Anywhere))
                && Same(a.Table(RulePlace.WordStart), b.Table(RulePlace.WordStart))
                && Same(a.Table(RulePlace.AfterVowel), b.Table(RulePlace.AfterVowel));
        }
    }

    public static class ProfilesWriter
    {
        /// The notes at the top of the file ("_readme"), or null.
        public static List<string> Readme(string json)
        {
            try
            {
                if (MiniJson.Parse(json) is Dictionary<string, object> root && root.TryGetValue("_readme", out var r) && r is List<object> lines)
                    return lines.OfType<string>().ToList();
            }
            catch (FormatException) { }
            return null;
        }

        /// The same layout as the hand-written file (and the Mac app): one rule per line, single letters first.
        public static string Serialize(IList<Profile> profiles, IList<string> readme)
        {
            string Table(Dictionary<string, string> d, string indent)
            {
                if (d.Count == 0) return "{}";
                var lines = ProfileRules.Sorted(d).Select(x => $"{indent}  {Quote(x.Key)}: {Quote(x.Value)}");
                return "{\n" + string.Join(",\n", lines) + "\n" + indent + "}";
            }

            var top = new List<string>();
            if (readme != null && readme.Count > 0)
                top.Add("  \"_readme\": [\n" + string.Join(",\n", readme.Select(l => "    " + Quote(l))) + "\n  ]");
            var items = profiles.Select(p =>
            {
                var fields = new List<string>
                {
                    "\"id\": " + Quote(p.Id),
                    "\"name\": " + Quote(p.Name),
                    "\"badge\": " + Quote(p.Badge),
                    "\"rules\": " + Table(p.Table(RulePlace.Anywhere), "      "),
                };
                if (p.Table(RulePlace.WordStart).Count > 0) fields.Add("\"wordStart\": " + Table(p.WordStart, "      "));
                if (p.Table(RulePlace.AfterVowel).Count > 0) fields.Add("\"afterVowel\": " + Table(p.AfterVowel, "      "));
                if (!string.IsNullOrEmpty(p.Vowels)) fields.Add("\"vowels\": " + Quote(p.Vowels));
                return "    {\n" + string.Join(",\n", fields.Select(f => "      " + f)) + "\n    }";
            });
            top.Add("  \"profiles\": [\n" + string.Join(",\n", items) + "\n  ]");
            return "{\n" + string.Join(",\n", top) + "\n}\n";
        }

        /// A JSON string literal; non-ASCII letters stay as they are (like Swift's JSONEncoder).
        public static string Quote(string s)
        {
            var sb = new StringBuilder("\"");
            foreach (var c in s ?? "")
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    case '\b': sb.Append("\\b"); break;
                    case '\f': sb.Append("\\f"); break;
                    default:
                        if (c < 0x20) sb.Append("\\u").Append(((int)c).ToString("x4"));
                        else sb.Append(c);
                        break;
                }
            }
            return sb.Append('"').ToString();
        }
    }
}
