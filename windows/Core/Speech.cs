using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;

namespace Harf
{
    // Dictation's speech recognition, with tinyasr (github.com/dkaraush/tinyasr, GPL-3.0-or-later): its models, live
    // recognition and language detector, and which recognized words to type. Port of mac/Speech/Recognizer.swift and
    // mac/Sources/SpeechText.swift. Runs wherever tinyasr does: tinyasr.dll in Harf, libtinyasr.dylib in the tests.

    /// The language dictation listens for. With Automatic, Harf tells from the first words which of the three it is.
    public enum DictationLanguage { Automatic, Uzbek, English, Russian }

    /// How dictated Uzbek is written.
    public enum UzbekAlphabet { Latin, Cyrillic, New }

    /// What one dictation is in, once known: which model listens, for what, and how its words are spelled.
    public enum Spoken { UzbekLatin, UzbekCyrillic, UzbekNew, English, Russian }

    public static class Speaking
    {
        public static Spoken Of(UzbekAlphabet uzbek) =>
            uzbek == UzbekAlphabet.Cyrillic ? Spoken.UzbekCyrillic : uzbek == UzbekAlphabet.New ? Spoken.UzbekNew : Spoken.UzbekLatin;

        /// For a chosen language; null for Automatic, which has to listen first.
        public static Spoken? Of(DictationLanguage language, UzbekAlphabet uzbek)
        {
            switch (language)
            {
                case DictationLanguage.Uzbek: return Of(uzbek);
                case DictationLanguage.English: return Spoken.English;
                case DictationLanguage.Russian: return Spoken.Russian;
                default: return null;
            }
        }

        /// From the language detector's code, or tinyasr's when it goes over to another language.
        public static Spoken? Detected(string code, UzbekAlphabet uzbek)
        {
            switch (code)
            {
                case "uz": return Of(uzbek);
                case "en": return Spoken.English;
                case "ru": return Spoken.Russian;
                default: return null;
            }
        }

        /// The model's language code for English and Russian, which can switch within a dictation.
        public static string Code(this Spoken spoken) =>
            spoken == Spoken.English ? "en" : spoken == Spoken.Russian ? "ru" : null;

        public static string Badge(this Spoken spoken)
        {
            switch (spoken)
            {
                case Spoken.UzbekLatin: return "OʻZ";
                case Spoken.UzbekCyrillic: return "ЎЗ";
                case Spoken.UzbekNew: return "ÖZ";
                case Spoken.English: return "EN";
                default: return "RU";
            }
        }

        public static string ModelFile(this Spoken spoken) =>
            spoken == Spoken.English || spoken == Spoken.Russian ? "en-ru-uk.tzf" : "uz.tzf";

        /// What tinyasr listens for. People switch languages as they speak, so each reaches the other two: in Uzbek
        /// Cyrillic tinyasr writes English in Latin and Russian as Russian; its Uzbek Latin with Russian writes Russian
        /// words in Cyrillic and English too; English and Russian go back and forth by sentence.
        public static string Languages(this Spoken spoken)
        {
            switch (spoken)
            {
                case Spoken.UzbekCyrillic: return "uz-Cyrl";
                case Spoken.English: return "en,ru";
                case Spoken.Russian: return "ru,en";
                default: return "uz-Latin-Russian";
            }
        }

        /// The Harf alphabet whose rules turn tinyasr's Uzbek Latin into the letters wanted (oʻ gʻ ʼ, or ö ğ ş ç).
        public static string Alphabet(this Spoken spoken) =>
            spoken == Spoken.UzbekLatin ? "latin" : spoken == Spoken.UzbekNew ? "new-latin" : null;

        /// tinyasr's Uzbek Latin can write ş ç ğ ö (mostly in Russian words): back to sh ch gʻ oʻ before the
        /// alphabet's rules, which turn them into ş ç ğ ö again for the new alphabet.
        public static string PlainLatin(string text)
        {
            var plain = new StringBuilder(text.Length);
            foreach (var c in text)
            {
                switch (c)
                {
                    case 'ş': plain.Append("sh"); break;
                    case 'Ş': plain.Append("Sh"); break;
                    case 'ç': plain.Append("ch"); break;
                    case 'Ç': plain.Append("Ch"); break;
                    case 'ğ': plain.Append("g'"); break;
                    case 'Ğ': plain.Append("G'"); break;
                    case 'ö': plain.Append("o'"); break;
                    case 'Ö': plain.Append("O'"); break;
                    default: plain.Append(c); break;
                }
            }
            return plain.ToString();
        }
    }

    internal static class Native
    {
        private const string Library = "tinyasr";

        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern IntPtr tinyasr_load(byte[] asr, UIntPtr asrLength, byte[] vad, UIntPtr vadLength, byte[] error, UIntPtr errorLength);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern void tinyasr_free(IntPtr models);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern void tinyasr_set_threads(IntPtr models, uint threads);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern uint tinyasr_lang_count(IntPtr models);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern IntPtr tinyasr_lang(IntPtr models, uint index);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern IntPtr tinyasr_session_new(IntPtr models, byte[] languages, byte[] startLanguage, IntPtr clock, uint beam, int lowCpu);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern IntPtr tinyasr_session_push(IntPtr session, float[] pcm, UIntPtr count);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern IntPtr tinyasr_session_finish(IntPtr session);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern void tinyasr_session_free(IntPtr session);

        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern IntPtr tinylid_load(byte[] model, UIntPtr length);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern void tinylid_free(IntPtr model);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern int tinylid_set_vad(IntPtr model, byte[] vad, UIntPtr length);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern uint tinylid_num_languages(IntPtr model);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern IntPtr tinylid_language(IntPtr model, uint index);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern long tinylid_speech(IntPtr model, float[] audio, UIntPtr count, float[] output);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern int tinylid_predict(IntPtr model, float[] audio, UIntPtr count, uint sampleRate, int exact, float[] probabilities);
        [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
        public static extern int tinylid_restrict(IntPtr model, float[] probabilities, byte[] languages, float[] output);

        /// A C string for tinyasr: UTF-8, ending in a zero byte.
        public static byte[] CString(string text) => Encoding.UTF8.GetBytes(text + "\0");

        /// A UTF-8 C string from tinyasr (.NET Framework has no Marshal.PtrToStringUTF8).
        public static string Text(IntPtr pointer)
        {
            if (pointer == IntPtr.Zero) return null;
            int length = 0;
            while (Marshal.ReadByte(pointer, length) != 0) length++;
            var bytes = new byte[length];
            Marshal.Copy(pointer, bytes, 0, length);
            return Encoding.UTF8.GetString(bytes);
        }

        public static int Threads => Math.Max(1, Math.Min(Environment.ProcessorCount / 2, 6));
    }

    /// A tinyasr recognizer (.tzf) with Silero VAD, loaded from their files' bytes. Not for two threads at once.
    public sealed class SpeechModel : IDisposable
    {
        internal IntPtr Pointer { get; private set; }
        public readonly List<string> Languages = new List<string>();

        public SpeechModel(byte[] asr, byte[] vad)
        {
            var error = new byte[512];
            Pointer = Native.tinyasr_load(asr, (UIntPtr)asr.Length, vad, (UIntPtr)vad.Length, error, (UIntPtr)error.Length);
            if (Pointer == IntPtr.Zero)
                throw new InvalidOperationException(Encoding.UTF8.GetString(error).TrimEnd('\0'));
            Native.tinyasr_set_threads(Pointer, (uint)Native.Threads);
            uint count = Native.tinyasr_lang_count(Pointer);
            for (uint i = 0; i < count; i++) Languages.Add(Native.Text(Native.tinyasr_lang(Pointer, i)));
        }

        public void Dispose()
        {
            if (Pointer != IntPtr.Zero) Native.tinyasr_free(Pointer);
            Pointer = IntPtr.Zero;
        }
    }

    /// Live recognition: 16 kHz mono audio goes in while the person speaks and words come back as they are recognized.
    public sealed class SpeechStream : IDisposable
    {
        private IntPtr session;
        private readonly SpeechModel model; // the session reads the model's memory

        /// languages: one of the model's languages, or several separated by commas (each sentence then in the one
        /// tinyasr is surest of). It starts in the first.
        public SpeechStream(SpeechModel model, string languages)
        {
            this.model = model;
            var first = languages.Split(',')[0];
            session = Native.tinyasr_session_new(model.Pointer, Native.CString(languages), Native.CString(first), IntPtr.Zero, 4, 0);
            if (session == IntPtr.Zero) throw new InvalidOperationException("tinyasr could not start listening in " + languages);
        }

        public List<SpeechEvent> Push(float[] samples)
        {
            if (samples.Length == 0) return new List<SpeechEvent>();
            return SpeechEvent.Parse(Native.Text(Native.tinyasr_session_push(session, samples, (UIntPtr)samples.Length)));
        }

        /// The speech has ended: the words still open become final.
        public List<SpeechEvent> Finish() => SpeechEvent.Parse(Native.Text(Native.tinyasr_session_finish(session)));

        public void Dispose()
        {
            if (session != IntPtr.Zero) Native.tinyasr_session_free(session);
            session = IntPtr.Zero;
            GC.KeepAlive(model);
        }
    }

    /// Tells which language someone is speaking, with tinylid (part of tinyasr), from their first words.
    public sealed class LanguageDetector : IDisposable
    {
        private IntPtr pointer;
        private readonly List<string> codes = new List<string>();
        /// The languages Harf can write: anything else counts as the closest of these.
        private readonly string[] choices;

        public LanguageDetector(byte[] model, byte[] vad, params string[] choices)
        {
            pointer = Native.tinylid_load(model, (UIntPtr)model.Length);
            if (pointer == IntPtr.Zero) throw new InvalidOperationException("tinylid.bin is not a tinylid model");
            if (Native.tinylid_set_vad(pointer, vad, (UIntPtr)vad.Length) != 0)
            {
                Dispose();
                throw new InvalidOperationException("silero_vad.onnx is not a Silero VAD");
            }
            uint count = Native.tinylid_num_languages(pointer);
            for (uint i = 0; i < count; i++) codes.Add(Native.Text(Native.tinylid_language(pointer, i)));
            this.choices = choices;
        }

        /// The language of the speech in 16 kHz audio, one of the choices, once it is clear enough; null while there
        /// is too little speech to tell. With lastChance it takes the likeliest of whatever there is.
        public string Detect(float[] audio, bool lastChance = false)
        {
            if (!Listen(audio, out string best, out bool sure, out double seconds) || seconds < (lastChance ? 0.3 : 0.8)) return null;
            // Sure, or as sure as it will get: waiting longer would only hold the typing back.
            return lastChance || sure || seconds >= 2 ? best : null;
        }

        /// True only when the detector is sure audio holds a second or more of speech in code (to tell an English
        /// sentence inside Uzbek dictation, where a wrong yes would misspell Uzbek).
        public bool IsSurely(string code, float[] audio) =>
            Listen(audio, out string best, out bool sure, out double seconds) && seconds >= 1 && sure && best == code;

        private bool Listen(float[] audio, out string best, out bool sure, out double seconds)
        {
            best = null;
            sure = false;
            var speech = new float[audio.Length];
            long found = Native.tinylid_speech(pointer, audio, (UIntPtr)audio.Length, speech);
            seconds = Math.Max(found, 0) / 16000.0;
            if (found <= 0) return false;
            var probabilities = new float[codes.Count];
            if (Native.tinylid_predict(pointer, speech, (UIntPtr)found, 16000, 0, probabilities) != 0) return false;
            if (Native.tinylid_restrict(pointer, probabilities, Native.CString(string.Join(",", choices)), probabilities) != 0) return false;
            // Narrowed to the choices, the rest of the probability goes to "other": compare the choices with each other.
            var scores = choices.Select(code => codes.IndexOf(code) is int i && i >= 0 ? probabilities[i] : 0f).ToArray();
            float total = scores.Sum();
            if (total <= 0) return false;
            int top = Array.IndexOf(scores, scores.Max());
            best = choices[top];
            sure = total >= 0.3f && scores[top] / total >= 0.85f;
            return true;
        }

        public void Dispose()
        {
            if (pointer != IntPtr.Zero) Native.tinylid_free(pointer);
            pointer = IntPtr.Zero;
        }
    }

    /// One word as tinyasr writes it, punctuation included ("Salom,"), with when it was said (seconds).
    public sealed class SpeechWord
    {
        public string Text;
        public double Start;
        public double End;
        /// Written straight after the word before it, with no space (Chinese, Khmer).
        public bool Join;
        /// Set on the words of a sentence the detector is sure was English, inside Uzbek dictation: they keep their
        /// English spelling.
        public bool English;

        public double Middle => (Start + End) / 2;

        /// True for a word with letters Uzbek Latin doesn't use (w, or a c that isn't part of ch): a foreign word,
        /// such as an English one, that should keep its spelling in the new alphabet (check, show, Coca-Cola).
        public static bool IsForeign(string text)
        {
            var letters = text.ToLowerInvariant();
            for (int i = 0; i < letters.Length; i++)
            {
                if (letters[i] == 'w') return true;
                if (letters[i] == 'c' && (i + 1 == letters.Length || letters[i + 1] != 'h')) return true;
            }
            return false;
        }

        /// The word without capitals or punctuation, to tell whether two readings wrote the same word.
        public string Bare => new string(Text.ToLowerInvariant().Where(char.IsLetterOrDigit).ToArray());
    }

    public sealed class SpeechEvent
    {
        /// "commit": final words, after the final words before them. "partial": the sentence being said, replacing
        /// the last one (Open: tinyasr's full-context reading of it; Tail: the newest words, a quicker guess).
        /// "language": allowed several languages, tinyasr went over to Language.
        public string Type;
        public List<SpeechWord> Words = new List<SpeechWord>();
        public List<SpeechWord> Open = new List<SpeechWord>();
        public List<SpeechWord> Tail = new List<SpeechWord>();
        public string Language;

        /// tinyasr's events, from the JSON its sessions return.
        public static List<SpeechEvent> Parse(string json)
        {
            var events = new List<SpeechEvent>();
            if (string.IsNullOrEmpty(json) || !(MiniJson.Parse(json) is List<object> raw)) return events;
            foreach (var item in raw.OfType<Dictionary<string, object>>())
            {
                var type = item.TryGetValue("type", out var t) ? t as string : null;
                if (type != "commit" && type != "partial" && type != "language") continue;
                events.Add(new SpeechEvent
                {
                    Type = type,
                    Words = WordsIn(item, "words"),
                    Open = WordsIn(item, "open"),
                    Tail = WordsIn(item, "tail"),
                    Language = item.TryGetValue("lang", out var l) ? l as string : null,
                });
            }
            return events;
        }

        private static List<SpeechWord> WordsIn(Dictionary<string, object> item, string key)
        {
            if (!item.TryGetValue(key, out var value) || !(value is List<object> list)) return new List<SpeechWord>();
            return list.OfType<Dictionary<string, object>>().Select(w => new SpeechWord
            {
                Text = w.TryGetValue("text", out var x) ? x as string ?? "" : "",
                Start = w.TryGetValue("start", out var s) && s is double start ? start : 0,
                End = w.TryGetValue("end", out var e) && e is double end ? end : 0,
                Join = w.TryGetValue("join", out var j) && j is bool join && join,
            }).ToList();
        }
    }

    /// The words of one dictation so far, kept up to date from tinyasr's events, and which of them to type.
    /// tinyasr re-reads the sentence being said about every third of a second, so a word in its middle can change
    /// several times. While a sentence is being said its words are only added, never taken back: a word is typed once
    /// another word follows it. When tinyasr makes the sentence final, what was typed is put right in one go.
    public sealed class LiveTranscript
    {
        public readonly List<SpeechWord> Final = new List<SpeechWord>();
        public List<SpeechWord> Open = new List<SpeechWord>();
        public List<SpeechWord> Tail = new List<SpeechWord>();
        /// The words of the sentence being said that have been typed, in the reading they were typed from.
        public readonly List<SpeechWord> TypedOpen = new List<SpeechWord>();

        public void Apply(IEnumerable<SpeechEvent> events)
        {
            foreach (var e in events)
            {
                if (e.Type == "commit")
                {
                    Final.AddRange(e.Words);
                    Open.RemoveRange(0, Math.Min(e.Words.Count, Open.Count));
                    var last = e.Words.LastOrDefault();
                    if (last != null)
                    {
                        int through = Find(last, TypedOpen);
                        if (through < 0) through = TypedOpen.FindLastIndex(w => w.Middle < last.End);
                        if (through >= 0) TypedOpen.RemoveRange(0, through + 1);
                    }
                }
                else if (e.Type == "partial")
                {
                    Open = e.Open;
                    Tail = e.Tail;
                    // Type the words after the last typed one, all but the newest, which is the likeliest to change.
                    var candidates = Open.Take(Math.Max(0, Open.Count - 1)).ToList();
                    int next = 0;
                    var lastTyped = TypedOpen.LastOrDefault();
                    if (lastTyped != null)
                    {
                        int same = Find(lastTyped, candidates);
                        next = same >= 0 ? same + 1 : candidates.FindIndex(w => w.Middle > lastTyped.End);
                        if (next < 0) next = candidates.Count;
                    }
                    TypedOpen.AddRange(candidates.Skip(next).Where(w => w.Text.Length > 0));
                }
            }
        }

        /// Where word is in words: the same word, said at about the same time. Readings move a word's time a little.
        private static int Find(SpeechWord word, List<SpeechWord> words)
        {
            int found = -1;
            double closest = double.MaxValue;
            var key = word.Bare;
            for (int i = 0; i < words.Count; i++)
            {
                double off = Math.Abs(words[i].Start - word.Start);
                if (words[i].Bare == key && off < 0.7 && off < closest)
                {
                    found = i;
                    closest = off;
                }
            }
            return found;
        }

        /// What to type: the final words, then the words of the sentence being said that are typed so far.
        public string Text => Spelled(w => w.Text);

        /// The same, with each word written by spell.
        public string Spelled(Func<SpeechWord, string> spell)
        {
            var text = new StringBuilder();
            foreach (var word in Final.Concat(TypedOpen).Where(w => w.Text.Length > 0))
            {
                if (text.Length > 0 && !word.Join) text.Append(' ');
                text.Append(spell(word));
            }
            return text.ToString();
        }
    }

    /// What dictation has typed so far, so a word that changes is fixed with as few backspaces as possible.
    public sealed class ScreenText
    {
        /// In UTF-16 units: a Backspace deletes one of these (a letter like "oʻ" is two).
        public string Shown { get; private set; } = "";

        /// The backspaces and the text that turn what is shown into text; false when nothing changes.
        public bool Update(string text, out int delete, out string insert)
        {
            int common = 0;
            while (common < Shown.Length && common < text.Length && Shown[common] == text[common]) common++;
            // Never split a surrogate pair.
            if (common > 0 && char.IsHighSurrogate(text, common - 1)) common--;
            delete = Shown.Length - common;
            insert = text.Substring(common);
            bool changed = delete > 0 || insert.Length > 0;
            Shown = text;
            return changed;
        }
    }
}
