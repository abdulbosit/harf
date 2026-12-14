// Port of mac/Sources/Engine.swift. Keep the two in step: shared/typing-tests.json checks both.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;

namespace Harf
{
    /// One alphabet you can type in (e.g. Uzbek Cyrillic). Loaded from profiles.json.
    public sealed class Profile
    {
        public string Id = "";
        public string Name = "";
        /// Short text shown on the tray icon while this profile is on.
        public string Badge = "";
        /// What you type -> what appears. Matched case-insensitively, longest match wins.
        public Dictionary<string, string> Rules = new Dictionary<string, string>();
        /// Like Rules, but only at the start of a word. Checked first.
        public Dictionary<string, string> WordStart = new Dictionary<string, string>();
        /// Like Rules, but only right after a vowel (see Vowels). Checked before Rules.
        public Dictionary<string, string> AfterVowel = new Dictionary<string, string>();
        /// Output characters that count as vowels for AfterVowel.
        public string Vowels = "";
    }

    public struct Token
    {
        public readonly string Raw;
        public readonly string Out;
        public Token(string raw, string output) { Raw = raw; Out = output; }
    }

    /// Turns a whole word of typed Latin into output text using one profile's rules.
    public sealed class Transliterator
    {
        /// Apostrophe-like characters. In rules they are all written as '.
        public static readonly HashSet<char> Apostrophes = new HashSet<char> { '\'', '`', '‘', '’', 'ʻ', 'ʼ' };

        public Profile Profile { get; }
        private readonly Dictionary<string, string> rules;
        private readonly Dictionary<string, string> wordStart;
        private readonly Dictionary<string, string> afterVowel;
        private readonly HashSet<char> vowels;
        private readonly int maxKeyLength;
        private readonly HashSet<char> keyChars;

        public Transliterator(Profile profile)
        {
            Profile = profile;
            rules = Normalized(profile.Rules);
            wordStart = Normalized(profile.WordStart);
            afterVowel = Normalized(profile.AfterVowel);
            var v = profile.Vowels ?? "";
            vowels = new HashSet<char>(v.ToLowerInvariant() + v.ToUpperInvariant());
            var keys = rules.Keys.Concat(wordStart.Keys).Concat(afterVowel.Keys).ToList();
            maxKeyLength = Math.Max(1, keys.Count == 0 ? 1 : keys.Max(k => k.Length));
            keyChars = new HashSet<char>(keys.SelectMany(k => k));
        }

        /// Converts a whole text exactly as if it were typed key by key (used for previews).
        public string Convert(string text)
        {
            var session = new TypingSession(this);
            var screen = new StringBuilder();
            foreach (var ch in text ?? "")
            {
                var action = session.Type(ch);
                if (action.PassThrough)
                {
                    screen.Append(ch);
                }
                else
                {
                    screen.Length -= Math.Min(action.DeleteCount, screen.Length);
                    screen.Append(action.Insert);
                }
            }
            return screen.ToString();
        }

        public static string Normalize(string s)
        {
            var lower = s.ToLowerInvariant();
            var sb = new StringBuilder(lower.Length);
            foreach (var c in lower) sb.Append(Apostrophes.Contains(c) ? '\'' : c);
            return sb.ToString();
        }

        private static Dictionary<string, string> Normalized(Dictionary<string, string> d)
        {
            var result = new Dictionary<string, string>();
            if (d == null) return result;
            foreach (var pair in d)
                if (!string.IsNullOrEmpty(pair.Key)) result[Normalize(pair.Key)] = pair.Value ?? "";
            return result;
        }

        /// True for characters that can be part of a word (letters, and anything used in a rule).
        public bool IsWordChar(char c)
        {
            if (char.IsLetter(c)) return true;
            var n = Normalize(c.ToString());
            return n.Length == 1 && keyChars.Contains(n[0]);
        }

        public List<Token> Tokenize(string raw)
        {
            var tokens = new List<Token>();
            int i = 0;
            while (i < raw.Length)
            {
                var prevOut = tokens.Count > 0 ? tokens[tokens.Count - 1].Out : "";
                bool prevIsVowel = prevOut.Length > 0 && vowels.Contains(prevOut[prevOut.Length - 1]);
                int lettersBefore = 0;
                bool allUpperBefore = true;
                for (int k = 0; k < i; k++)
                {
                    if (!char.IsLetter(raw[k])) continue;
                    lettersBefore++;
                    if (!char.IsUpper(raw[k])) allUpperBefore = false;
                }
                bool allCapsWord = lettersBefore >= 2 && allUpperBefore;

                Token? match = null;
                int matchLength = 0;
                for (int length = Math.Min(maxKeyLength, raw.Length - i); length > 0 && match == null; length--)
                {
                    var chunk = raw.Substring(i, length);
                    if (Lookup(Normalize(chunk), i == 0, prevIsVowel, out var output))
                    {
                        match = new Token(chunk, MatchCase(chunk, output, allCapsWord));
                        matchLength = length;
                    }
                }
                if (match.HasValue)
                {
                    tokens.Add(match.Value);
                    i += matchLength;
                }
                else
                {
                    var c = raw[i].ToString();
                    tokens.Add(new Token(c, c));
                    i += 1;
                }
            }
            return tokens;
        }

        private bool Lookup(string key, bool atWordStart, bool isAfterVowel, out string output)
        {
            if (atWordStart && wordStart.TryGetValue(key, out output)) return true;
            if (isAfterVowel && afterVowel.TryGetValue(key, out output)) return true;
            return rules.TryGetValue(key, out output);
        }

        /// sh -> ш, Sh -> Ш, SH -> Ш, O' -> Oʻ.
        /// Rules typed without letters ('' -> ь) follow the word: SENTYABR'' -> СЕНТЯБРЬ.
        public static string MatchCase(string raw, string output, bool allCapsWord = false)
        {
            var letters = raw.Where(char.IsLetter).ToList();
            if (letters.Count == 0) return allCapsWord ? output.ToUpperInvariant() : output;
            if (!char.IsUpper(letters[0]) || output.Length == 0) return output;
            if (letters.Count > 1 && letters.All(char.IsUpper)) return output.ToUpperInvariant();
            return char.ToUpperInvariant(output[0]) + output.Substring(1);
        }
    }

    public struct KeyAction
    {
        /// Let the original key through unchanged.
        public readonly bool PassThrough;
        /// Otherwise: swallow the key, press Backspace DeleteCount times, then type Insert.
        public readonly int DeleteCount;
        public readonly string Insert;

        private KeyAction(bool passThrough, int deleteCount, string insert)
        {
            PassThrough = passThrough;
            DeleteCount = deleteCount;
            Insert = insert;
        }

        public static readonly KeyAction Pass = new KeyAction(true, 0, "");
        public static KeyAction Replace(int deleteCount, string insert) => new KeyAction(false, deleteCount, insert);
    }

    /// Remembers the word being typed and works out what to change on screen after each key.
    public sealed class TypingSession
    {
        public const int MaxWordLength = 64;
        public Transliterator Engine { get; }
        private string raw = "";
        private List<Token> tokens = new List<Token>();
        private string shown = "";

        public TypingSession(Transliterator engine) { Engine = engine; }

        public void Reset()
        {
            raw = "";
            tokens = new List<Token>();
            shown = "";
        }

        public KeyAction Type(char ch)
        {
            // A leading quote is punctuation, not a tutuq belgisi.
            if ((raw.Length == 0 && Transliterator.Apostrophes.Contains(ch)) || !Engine.IsWordChar(ch))
            {
                Reset();
                return KeyAction.Pass;
            }
            if (raw.Length >= MaxWordLength) Reset();

            var newRaw = raw + ch;
            var newTokens = Engine.Tokenize(newRaw);
            var newShown = string.Concat(newTokens.Select(t => t.Out));

            int common = 0;
            while (common < shown.Length && common < newShown.Length && shown[common] == newShown[common]) common++;
            int deleteCount = shown.Length - common;
            var insert = newShown.Substring(common);

            raw = newRaw;
            tokens = newTokens;
            shown = newShown;

            if (deleteCount == 0 && insert == ch.ToString()) return KeyAction.Pass;
            return KeyAction.Replace(deleteCount, insert);
        }

        /// The user pressed Backspace (it is let through and deletes one character).
        public void Backspace()
        {
            if (tokens.Count == 0 || tokens[tokens.Count - 1].Out.Length != 1)
            {
                Reset();
                return;
            }
            tokens.RemoveAt(tokens.Count - 1);
            raw = string.Concat(tokens.Select(t => t.Raw));
            shown = string.Concat(tokens.Select(t => t.Out));
        }
    }
}
