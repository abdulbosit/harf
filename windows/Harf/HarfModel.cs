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
