using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace Harf
{
    /// The words Harf shows, in the language chosen in Settings: L.T("menu.quit").
    /// They come from shared/strings.json, built into Harf.exe.
    internal static class L
    {
        private static readonly StringTable table = new StringTable(ReadBuiltIn(), "win");

        /// The language in use (an id from strings.json).
        public static string Language { get; private set; } = FirstLanguage();

        public static IList<StringTable.Language> Languages => table.Languages;
        public static IEnumerable<string> Keys => table.Entries.Keys;

        /// Raised after the language changes, on the thread that changed it.
        public static event Action LanguageChanged;

        /// The text for a key, with {0}, {1}… filled in.
        public static string T(string key, params object[] args) => StringTable.Format(table.Text(key, Language), args);

        /// A counted phrase: "1 rule", "5 rules".
        public static string Plural(string key, long count) => table.Plural(key, Language, count);

        /// The words before and after {0}, for a sentence with a key drawn in the middle of it.
        public static void Around(string key, out string before, out string after)
        {
            var text = table.Text(key, Language);
            int at = text.IndexOf("{0}", StringComparison.Ordinal);
            before = at < 0 ? text : text.Substring(0, at);
            after = at < 0 ? "" : text.Substring(at + 3);
        }

        public static void SetLanguage(string id)
        {
            if (!table.Supports(id) || id == Language) return;
            Language = id;
            Settings.Language = id;
            LanguageChanged?.Invoke();
        }

        /// The language chosen before, or else the best match for Windows' display language.
        private static string FirstLanguage()
        {
            string saved = null;
            try { saved = Settings.Language; } catch (Exception) { }
            if (table.Supports(saved)) return saved;
            return StringTable.Match(new[] { CultureInfo.CurrentUICulture.Name, CultureInfo.CurrentCulture.Name });
        }

        private static string ReadBuiltIn()
        {
            using (var stream = typeof(L).Assembly.GetManifestResourceStream("Harf.strings.json"))
            using (var reader = new StreamReader(stream, Encoding.UTF8))
                return reader.ReadToEnd();
        }
    }
}
