// A tiny JSON reader, so Harf.exe needs no extra DLLs.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;

namespace Harf
{
    public static class MiniJson
    {
        /// Returns Dictionary&lt;string, object&gt;, List&lt;object&gt;, string, double, bool or null.
        public static object Parse(string text)
        {
            var parser = new Parser(text);
            var value = parser.Value();
            parser.SkipSpace();
            if (!parser.AtEnd) throw parser.Error("Unexpected text after the end");
            return value;
        }

        private sealed class Parser
        {
            private readonly string s;
            private int i;

            public Parser(string text)
            {
                s = text ?? "";
                if (s.Length > 0 && s[0] == '﻿') i = 1; // byte order mark
            }

            public bool AtEnd => i >= s.Length;

            public void SkipSpace()
            {
                while (!AtEnd && (s[i] == ' ' || s[i] == '\t' || s[i] == '\n' || s[i] == '\r')) i++;
            }

            public object Value()
            {
                SkipSpace();
                if (AtEnd) throw Error("Unexpected end of file");
                char c = s[i];
                switch (c)
                {
                    case '{': return ParseObject();
                    case '[': return ParseArray();
                    case '"': return ParseString();
                    case 't': Literal("true"); return true;
                    case 'f': Literal("false"); return false;
                    case 'n': Literal("null"); return null;
                }
                if (c == '-' || (c >= '0' && c <= '9')) return ParseNumber();
                throw Error($"Unexpected character '{c}'");
            }

            private Dictionary<string, object> ParseObject()
            {
                i++; // {
                var result = new Dictionary<string, object>();
                SkipSpace();
                if (!AtEnd && s[i] == '}') { i++; return result; }
                while (true)
                {
                    SkipSpace();
                    if (AtEnd || s[i] != '"') throw Error("Expected a \"key\" in quotes");
                    var key = ParseString();
                    SkipSpace();
                    Expect(':');
                    result[key] = Value();
                    SkipSpace();
                    if (!AtEnd && s[i] == ',') { i++; continue; }
                    Expect('}');
                    return result;
                }
            }

            private List<object> ParseArray()
            {
                i++; // [
                var result = new List<object>();
                SkipSpace();
                if (!AtEnd && s[i] == ']') { i++; return result; }
                while (true)
                {
                    result.Add(Value());
                    SkipSpace();
                    if (!AtEnd && s[i] == ',') { i++; continue; }
                    Expect(']');
                    return result;
                }
            }

            private string ParseString()
            {
                i++; // opening quote
                var sb = new StringBuilder();
                while (true)
                {
                    if (AtEnd) throw Error("A string is missing its closing \"");
                    char c = s[i++];
                    if (c == '"') return sb.ToString();
                    if (c == '\\')
                    {
                        if (AtEnd) throw Error("A string is missing its closing \"");
                        char e = s[i++];
                        switch (e)
                        {
                            case '"': sb.Append('"'); break;
                            case '\\': sb.Append('\\'); break;
                            case '/': sb.Append('/'); break;
                            case 'b': sb.Append('\b'); break;
                            case 'f': sb.Append('\f'); break;
                            case 'n': sb.Append('\n'); break;
                            case 'r': sb.Append('\r'); break;
                            case 't': sb.Append('\t'); break;
                            case 'u':
                                if (i + 4 > s.Length || !int.TryParse(s.Substring(i, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture, out int code))
                                    throw Error("Bad \\u escape");
                                sb.Append((char)code);
                                i += 4;
                                break;
                            default: throw Error($"Unknown escape \\{e}");
                        }
                    }
                    else if (c < ' ')
                    {
                        i--;
                        throw Error("Line break inside a string");
                    }
                    else sb.Append(c);
                }
            }

            private double ParseNumber()
            {
                int start = i;
                while (!AtEnd && "+-0123456789.eE".IndexOf(s[i]) >= 0) i++;
                if (!double.TryParse(s.Substring(start, i - start), NumberStyles.Float, CultureInfo.InvariantCulture, out var n))
                    throw Error("Bad number");
                return n;
            }

            private void Literal(string word)
            {
                if (string.CompareOrdinal(s, i, word, 0, word.Length) != 0) throw Error("Unexpected text");
                i += word.Length;
            }

            private void Expect(char c)
            {
                SkipSpace();
                if (AtEnd || s[i] != c) throw Error($"Expected '{c}' (a missing comma or bracket?)");
                i++;
            }

            public FormatException Error(string message)
            {
                int line = 1, column = 1;
                for (int k = 0; k < Math.Min(i, s.Length); k++)
                {
                    if (s[k] == '\n') { line++; column = 1; } else column++;
                }
                return new FormatException($"{message} at line {line}, column {column}.");
            }
        }
    }

    /// Reads profiles.json (the same file format as the Mac app).
    public static class ProfilesJson
    {
        public static List<Profile> Parse(string json)
        {
            if (!(MiniJson.Parse(json) is Dictionary<string, object> root))
                throw new FormatException("The file must be one JSON object: { \"profiles\": [ ... ] }");
            if (!root.TryGetValue("profiles", out var list) || !(list is List<object> items))
                throw new FormatException("Missing the \"profiles\": [ ... ] list.");

            var profiles = new List<Profile>();
            foreach (var item in items)
            {
                if (!(item is Dictionary<string, object> o)) throw new FormatException("Each profile must be an object { ... }.");
                var id = Text(o, "id", required: true);
                profiles.Add(new Profile
                {
                    Id = id,
                    Name = Text(o, "name") ?? id,
                    Badge = Text(o, "badge") ?? id,
                    Rules = Map(o, "rules", id, required: true),
                    WordStart = Map(o, "wordStart", id),
                    AfterVowel = Map(o, "afterVowel", id),
                    Vowels = Text(o, "vowels") ?? "",
                });
            }
            if (profiles.Count == 0) throw new FormatException("The file has no profiles.");
            return profiles;
        }

        private static string Text(Dictionary<string, object> o, string key, bool required = false)
        {
            if (o.TryGetValue(key, out var value) && value is string s) return s;
            if (required) throw new FormatException($"A profile is missing \"{key}\".");
            return null;
        }

        private static Dictionary<string, string> Map(Dictionary<string, object> o, string key, string profileId, bool required = false)
        {
            var result = new Dictionary<string, string>();
            if (!o.TryGetValue(key, out var value) || value == null)
            {
                if (required) throw new FormatException($"Profile \"{profileId}\" is missing \"{key}\".");
                return result;
            }
            if (!(value is Dictionary<string, object> map))
                throw new FormatException($"\"{key}\" in profile \"{profileId}\" must be an object {{ \"sh\": \"ш\", ... }}.");
            foreach (var pair in map)
            {
                if (!(pair.Value is string s))
                    throw new FormatException($"In profile \"{profileId}\", \"{pair.Key}\" must map to text in quotes.");
                result[pair.Key] = s;
            }
            return result;
        }
    }
}
