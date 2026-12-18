using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using Microsoft.Win32;

namespace Harf
{
    /// Loads the rules from %APPDATA%\Harf\profiles.json (same format as on the Mac).
    internal sealed class ProfileStore
    {
        public readonly string Path;
        public List<Profile> Profiles { get; private set; } = new List<Profile>();
        private DateTime? loadedWriteTime;

        public ProfileStore()
        {
            var folder = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Harf");
            Path = System.IO.Path.Combine(folder, "profiles.json");
        }

        /// The default rules built into Harf.exe (a copy of shared/profiles.json).
        public static string BuiltInJson()
        {
            using (var stream = typeof(ProfileStore).Assembly.GetManifestResourceStream("Harf.profiles.json"))
            using (var reader = new StreamReader(stream, Encoding.UTF8))
                return reader.ReadToEnd();
        }

        /// Reads the file (writing the defaults there first if it doesn't exist yet).
        public void Load()
        {
            if (!File.Exists(Path))
            {
                Directory.CreateDirectory(System.IO.Path.GetDirectoryName(Path));
                File.WriteAllText(Path, BuiltInJson(), new UTF8Encoding(false));
            }
            // Remember the time even if parsing fails, so a broken file is reported once, not every poll.
            loadedWriteTime = WriteTime();
            Profiles = ProfilesJson.Parse(File.ReadAllText(Path, Encoding.UTF8));
        }

        public void UseBuiltIn() => Profiles = ProfilesJson.Parse(BuiltInJson());

        /// Writes the rules back to the file (keeping its notes) and reloads it.
        public void Save(IList<Profile> profiles)
        {
            var readme = (File.Exists(Path) ? ProfilesWriter.Readme(File.ReadAllText(Path, Encoding.UTF8)) : null)
                         ?? ProfilesWriter.Readme(BuiltInJson());
            Directory.CreateDirectory(System.IO.Path.GetDirectoryName(Path));
            var temp = Path + ".saving";
            File.WriteAllText(temp, ProfilesWriter.Serialize(profiles, readme), new UTF8Encoding(false));
            if (File.Exists(Path)) File.Replace(temp, Path, null);
            else File.Move(temp, Path);
            Load();
        }

        public bool FileChanged => WriteTime() != loadedWriteTime;

        private DateTime? WriteTime() => File.Exists(Path) ? File.GetLastWriteTimeUtc(Path) : (DateTime?)null;
    }

    /// Small settings kept in HKEY_CURRENT_USER\Software\Harf.
    internal static class Settings
    {
        private const string KeyPath = @"Software\Harf";
        private const string RunKeyPath = @"Software\Microsoft\Windows\CurrentVersion\Run";

        /// The profile being typed in; "" when Harf is off; null before the first run.
        public static string ActiveProfile
        {
            get => Read("ActiveProfile");
            set => Write("ActiveProfile", value ?? "");
        }

        /// What the toggle key switches back on.
        public static string LastProfile
        {
            get => Read("LastProfile");
            set => Write("LastProfile", value ?? "");
        }

        /// The language of Harf's menus and windows, once chosen (see L.cs).
        public static string Language
        {
            get => Read("Language");
            set => Write("Language", value);
        }

        /// Set once the welcome window has been seen.
        public static bool DidShowWelcome
        {
            get => Read("DidShowWelcome") == "1";
            set => Write("DidShowWelcome", value ? "1" : "0");
        }

        /// Holding right Ctrl dictates. On unless switched off.
        public static bool DictationOn
        {
            get => Read("DictationOn") != "0";
            set => Write("DictationOn", value ? "1" : "0");
        }

        /// "auto", "uz", "en" or "ru"; null before it is chosen.
        public static string DictationLanguage
        {
            get => Read("DictationLanguage");
            set => Write("DictationLanguage", value);
        }

        /// How dictated Uzbek is written: "latin", "cyrillic" or "new"; null before it is chosen.
        public static string DictationAlphabet
        {
            get => Read("DictationAlphabet");
            set => Write("DictationAlphabet", value);
        }

        public static bool StartWithWindows
        {
            get
            {
                using (var key = Registry.CurrentUser.OpenSubKey(RunKeyPath))
                    return key?.GetValue("Harf") is string;
            }
            set
            {
                using (var key = Registry.CurrentUser.CreateSubKey(RunKeyPath))
                {
                    if (value) key.SetValue("Harf", "\"" + System.Windows.Forms.Application.ExecutablePath + "\"");
                    else key.DeleteValue("Harf", false);
                }
            }
        }

        private static string Read(string name)
        {
            using (var key = Registry.CurrentUser.OpenSubKey(KeyPath))
                return key?.GetValue(name) as string;
        }

        private static void Write(string name, string value)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(KeyPath))
                key.SetValue(name, value);
        }
    }
}
