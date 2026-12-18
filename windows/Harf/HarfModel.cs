using System;
using System.Collections.Generic;
using System.Linq;

namespace Harf
{
    /// What the tray icon and the windows share: the alphabets, which one is on, and the settings.
    /// Port of mac/Sources/AppModel.swift.
    internal sealed class HarfModel
    {
        public readonly ProfileStore Store = new ProfileStore();
        public readonly KeyboardHook Hook;
        /// Raised (on the UI thread) whenever anything shown on screen may have changed.
        public event Action Changed;

        public HarfModel(KeyboardHook hook)
        {
            Hook = hook;
        }

        public List<Profile> Profiles => Store.Profiles;

        /// The alphabet being typed in, or null when Harf is off.
        public string ActiveId => string.IsNullOrEmpty(Settings.ActiveProfile) ? null : Settings.ActiveProfile;
        public Profile Active => Find(ActiveId);

        public Profile Find(string id) =>
            string.IsNullOrEmpty(id) ? null : Profiles.FirstOrDefault(p => p.Id == id);

        public void LoadRules()
        {
            try
            {
                Store.Load();
            }
            finally
            {
                Apply();
            }
        }

        public void UseBuiltInRules()
        {
            Store.UseBuiltIn();
            Apply();
        }

        public void Select(string id)
        {
            var current = Settings.ActiveProfile;
            if (!string.IsNullOrEmpty(current) && current != id) Settings.LastProfile = current;
            Settings.ActiveProfile = id ?? "";
            Apply();
        }

        public void Toggle()
        {
            var current = Settings.ActiveProfile;
            if (!string.IsNullOrEmpty(current))
            {
                Settings.LastProfile = current;
                Settings.ActiveProfile = "";
            }
            else
            {
                Settings.ActiveProfile = Find(Settings.LastProfile)?.Id ?? Profiles.FirstOrDefault()?.Id ?? "";
            }
            Apply();
        }

        public void Apply()
        {
            var profile = Active;
            if (profile == null && !string.IsNullOrEmpty(Settings.ActiveProfile)) Settings.ActiveProfile = "";
            Hook.Session = profile != null ? new TypingSession(new Transliterator(profile)) : null;
            Changed?.Invoke();
        }

        // MARK: Editing rules

        public void Update(Profile profile)
        {
            var all = Profiles.Select(p => p.Id == profile.Id ? profile : p).ToList();
            try
            {
                Store.Save(all);
            }
            finally
            {
                Apply();
            }
        }

        /// The rules this alphabet came with, if Harf ships one with this id.
        public Profile Original(string id) =>
            ProfilesJson.Parse(ProfileStore.BuiltInJson()).FirstOrDefault(p => p.Id == id);

        public void RestoreOriginal(string id)
        {
            var original = Original(id);
            if (original != null) Update(original);
        }

        // MARK: Settings

        /// The language of Harf's menus and windows.
        public string Language => L.Language;

        public void SetLanguage(string id)
        {
            L.SetLanguage(id);
            Changed?.Invoke();
        }

        // MARK: Dictation

        public Dictation Dictation { get; private set; }
        private DictationBar bar;
        /// The words of the dictation going on, and what of them is typed.
        private LiveTranscript transcript = new LiveTranscript();
        private ScreenText screen = new ScreenText();
        /// Turns tinyasr's text into the letters chosen (its Uzbek Latin into oʻ gʻ ʼ or ö ğ ş ç).
        private Func<string, string> spell = text => text;
        /// A space before the first word when this dictation goes on from the last one.
        private string lead = "";

        public bool DictationOn
        {
            get => Settings.DictationOn;
            set
            {
                Settings.DictationOn = value;
                Changed?.Invoke();
            }
        }

        public DictationLanguage DictationLanguage
        {
            get
            {
                switch (Settings.DictationLanguage)
                {
                    case "uz": return DictationLanguage.Uzbek;
                    case "en": return DictationLanguage.English;
                    case "ru": return DictationLanguage.Russian;
                    default: return DictationLanguage.Automatic;
                }
            }
            set
            {
                Settings.DictationLanguage = value == DictationLanguage.Uzbek ? "uz" : value == DictationLanguage.English ? "en"
                    : value == DictationLanguage.Russian ? "ru" : "auto";
                Changed?.Invoke();
            }
        }

        /// At first, the Uzbek of the alphabet being typed in.
        public UzbekAlphabet UzbekAlphabet
        {
            get
            {
                switch (Settings.DictationAlphabet ?? Settings.ActiveProfile ?? Settings.LastProfile)
                {
                    case "cyrillic": return UzbekAlphabet.Cyrillic;
                    case "new":
                    case "new-latin": return UzbekAlphabet.New;
                    default: return UzbekAlphabet.Latin;
                }
            }
            set
            {
                Settings.DictationAlphabet = value == UzbekAlphabet.Cyrillic ? "cyrillic" : value == UzbekAlphabet.New ? "new" : "latin";
                Changed?.Invoke();
            }
        }

        /// Connects dictation to the keys, the typing and the bar (which may be null when the windows can't load).
        public void AttachDictation(Dictation dictation, DictationBar dictationBar)
        {
            Dictation = dictation;
            bar = dictationBar;
            Hook.HoldStart += () => StartDictation(false);
            Hook.DoubleTap += () => StartDictation(true);
            Hook.HoldEnd += dictation.Finish;
            Hook.HoldCancel += dictation.Cancel;
            dictation.StateChanged += state =>
            {
                if (state != Dictation.State.Listening) Hook.HandsFree = false;
                bar?.Show(state);
                Changed?.Invoke();
            };
            dictation.LanguageHeard += Speaks;
            dictation.Heard += Heard;
            dictation.Level += level => bar?.Hear(level);
        }

        private void StartDictation(bool handsFree)
        {
            if (!DictationOn || Dictation == null || Dictation.Current != Dictation.State.Idle) return;
            if (Hook.IsSuspended?.Invoke() == true) return;
            transcript = new LiveTranscript();
            screen = new ScreenText();
            lead = Hook.FollowsDictation ? " " : "";
            spell = text => text;
            var known = Speaking.Of(DictationLanguage, UzbekAlphabet);
            Dictation.Start(DictationLanguage, UzbekAlphabet);
            Hook.HandsFree = handsFree && Dictation.Current == Dictation.State.Listening;
            // With Automatic, the bar shows a globe until the language is heard.
            bar?.ShowBadge(known?.Badge() ?? "");
        }

        /// The dictation's language is known: spell its words with that alphabet, and show its badge.
        private void Speaks(Spoken spoken)
        {
            var id = spoken.Alphabet();
            var alphabet = id == null ? null : Find(id) ?? Original(id);
            if (alphabet != null)
            {
                var engine = new Transliterator(alphabet);
                spell = text => engine.Convert(Speaking.PlainLatin(text));
            }
            else
            {
                spell = text => text;
            }
            bar?.ShowBadge(spoken.Badge());
        }

        /// New words from tinyasr: type what changed.
        private void Heard(List<SpeechEvent> events)
        {
            transcript.Apply(events);
            // English words in Uzbek dictation keep their spelling: those of a sentence heard as English, and words
            // with letters Uzbek Latin doesn't use.
            var text = transcript.Spelled(w => w.English || SpeechWord.IsForeign(w.Text) ? w.Text : spell(w.Text));
            if (screen.Update(text.Length == 0 ? "" : lead + text, out int delete, out string insert))
                Hook.ReplaceTyped(delete, insert);
            Hook.FollowsDictation = screen.Shown.Length > 0;
        }

        public bool StartWithWindows
        {
            get => Settings.StartWithWindows;
            set
            {
                Settings.StartWithWindows = value;
                Changed?.Invoke();
            }
        }
    }
}
