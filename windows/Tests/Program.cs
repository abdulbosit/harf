// Usage: dotnet run --project Tests -- <profiles.json> <typing-tests.json> [<models folder> <english.wav> <russian.wav>]
// Also checks shared/strings.json (next to profiles.json) against both apps' source files. With the models (and
// tinyasr built for this computer next to the tests: build.sh test-speech), also checks dictation's speech code.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using Harf;

Console.OutputEncoding = Encoding.UTF8;
if (args.Length != 2 && args.Length != 5)
{
    Console.WriteLine("usage: harf-tests <profiles.json> <typing-tests.json> [<models folder> <english.wav> <russian.wav>]");
    return 2;
}

var profiles = ProfilesJson.Parse(File.ReadAllText(args[0], Encoding.UTF8));
var root = (Dictionary<string, object>)MiniJson.Parse(File.ReadAllText(args[1], Encoding.UTF8));
var tests = ((List<object>)root["tests"]).Cast<Dictionary<string, object>>().ToList();

int failures = 0;
foreach (var test in tests)
{
    var profileId = (string)test["profile"];
    var input = (string)test["type"];
    var expect = (string)test["expect"];
    bool mustPass = test.TryGetValue("allPassThrough", out var p) && p is bool b && b;

    var profile = profiles.FirstOrDefault(x => x.Id == profileId);
    if (profile == null)
    {
        failures++;
        Console.WriteLine($"FAIL  unknown profile {profileId}");
        continue;
    }
    var session = new TypingSession(new Transliterator(profile));
    var screen = new StringBuilder();
    bool retyped = false;
    foreach (var ch in input)
    {
        if (ch == '⌫')
        {
            session.Backspace();
            if (screen.Length > 0) screen.Length--;
        }
        else if (ch == ' ')
        {
            session.Reset(); // Space is a word breaker in the keyboard hook
            screen.Append(ch);
        }
        else
        {
            var action = session.Type(ch);
            if (action.PassThrough)
            {
                screen.Append(ch);
            }
            else
            {
                retyped = true;
                screen.Length -= Math.Min(action.DeleteCount, screen.Length);
                screen.Append(action.Insert);
            }
        }
    }
    var got = screen.ToString();
    if (got != expect)
    {
        failures++;
        Console.WriteLine($"FAIL  {profileId}: {input} → {got}   expected {expect}");
    }
    else if (mustPass && retyped)
    {
        failures++;
        Console.WriteLine($"FAIL  {profileId}: {input} retyped keys that should pass through");
    }
    else
    {
        Console.WriteLine($"ok    {profileId}: {input} → {got}");
    }
}
// Saving: writing the rules and reading them back must give the same rules and notes.
var profilesJson = File.ReadAllText(args[0], Encoding.UTF8);
var written = ProfilesWriter.Serialize(profiles, ProfilesWriter.Readme(profilesJson));
var reread = ProfilesJson.Parse(written);
bool roundTrip = reread.Count == profiles.Count && reread.Zip(profiles, (a, b) => a.SameAs(b)).All(x => x)
    && ProfilesWriter.Readme(written).SequenceEqual(ProfilesWriter.Readme(profilesJson));
Console.WriteLine(roundTrip ? "ok    saving keeps every rule" : "FAIL  saving changed the rules");
if (!roundTrip) failures++;
if (Environment.GetEnvironmentVariable("HARF_WRITE_SAVED") is string savedPath) File.WriteAllText(savedPath, written, new UTF8Encoding(false));

// Previews: Convert must match typing key by key.
var convert = new Transliterator(profiles.First(x => x.Id == "cyrillic")).Convert("o'g'il choy shahar");
Console.WriteLine(convert == "ўғил чой шаҳар" ? "ok    preview: o'g'il choy shahar → " + convert : "FAIL  preview gave " + convert);
if (convert != "ўғил чой шаҳар") failures++;

// Translations (shared/strings.json): complete, consistent, and matching what the two apps ask for.
int checks = 0;
void Check(bool ok, string what, IEnumerable<string> details = null)
{
    checks++;
    Console.WriteLine((ok ? "ok    " : "FAIL  ") + what);
    if (ok) return;
    failures++;
    foreach (var line in details ?? Enumerable.Empty<string>()) Console.WriteLine("        " + line);
}

var sharedFolder = Path.GetDirectoryName(Path.GetFullPath(args[0]));
var projectFolder = Path.GetDirectoryName(sharedFolder);
var stringsJson = File.ReadAllText(Path.Combine(sharedFolder, "strings.json"), Encoding.UTF8);
var win = new StringTable(stringsJson, "win");
var mac = new StringTable(stringsJson, "mac");
var languageIds = win.Languages.Select(l => l.Id).ToList();

var gaps = new List<string>();
foreach (var entry in win.Entries)
{
    foreach (var id in languageIds)
        if (!entry.Value.TryGetValue(id, out var text) || string.IsNullOrWhiteSpace(text)) gaps.Add($"{entry.Key}: no {id}");
    if (!entry.Value.TryGetValue("en", out var english)) continue;
    foreach (var value in entry.Value)
    {
        var parts = value.Key.Split('@');
        var language = parts[0];
        if (!languageIds.Contains(language) || parts.Length > 2 || (parts.Length == 2 && parts[1] != "mac" && parts[1] != "win"))
        {
            gaps.Add($"{entry.Key}: unknown language \"{value.Key}\"");
            continue;
        }
        if (!StringTable.Placeholders(value.Value).SetEquals(StringTable.Placeholders(english)))
            gaps.Add($"{entry.Key} [{value.Key}]: its {{0}} {{1}}… differ from English");
        int forms = value.Value.Split('|').Length;
        if (english.Contains('|') ? forms != StringTable.PluralFormCount(language) : forms != 1)
            gaps.Add($"{entry.Key} [{value.Key}]: wrong number of count forms");
    }
}
Check(gaps.Count == 0, $"translations: {win.Entries.Count} texts, each in {string.Join(", ", languageIds)}", gaps);

// Every key an app asks for must exist; every key in the file must be used by the right app.
var quotedKey = new Regex("\"((?:common|error|language|welcome|settings|alphabet|rule|key|about|menu|dictation|mac|win)\\.[A-Za-z0-9.]+)\"");
var xamlKey = new Regex(@"\{DynamicResource ([a-z]+\.[A-Za-z0-9.]+)\}");
HashSet<string> KeysIn(string folder, params string[] patterns)
{
    var found = new HashSet<string>();
    foreach (var pattern in patterns)
        foreach (var file in Directory.GetFiles(folder, pattern, SearchOption.AllDirectories))
        {
            if (file.Contains(Path.DirectorySeparatorChar + "obj" + Path.DirectorySeparatorChar)
                || file.Contains(Path.DirectorySeparatorChar + "bin" + Path.DirectorySeparatorChar)) continue;
            var source = File.ReadAllText(file, Encoding.UTF8);
            foreach (Match m in quotedKey.Matches(source)) found.Add(m.Groups[1].Value);
            foreach (Match m in xamlKey.Matches(source)) found.Add(m.Groups[1].Value);
        }
    return found;
}
var macKeys = KeysIn(Path.Combine(projectFolder, "mac", "Sources"), "*.swift");
var winKeys = KeysIn(Path.Combine(projectFolder, "windows", "Harf"), "*.cs", "*.xaml");
var keyProblems = new List<string>();
keyProblems.AddRange(macKeys.Where(k => !win.Entries.ContainsKey(k)).Select(k => $"the Mac app asks for {k}, which is not in strings.json"));
keyProblems.AddRange(winKeys.Where(k => !win.Entries.ContainsKey(k)).Select(k => $"the Windows app asks for {k}, which is not in strings.json"));
keyProblems.AddRange(macKeys.Where(k => k.StartsWith("win.")).Select(k => $"the Mac app uses the Windows text {k}"));
keyProblems.AddRange(winKeys.Where(k => k.StartsWith("mac.")).Select(k => $"the Windows app uses the Mac text {k}"));
keyProblems.AddRange(win.Entries.Keys.Where(k => !macKeys.Contains(k) && !winKeys.Contains(k)).Select(k => $"{k} is in strings.json but neither app uses it"));
Check(keyProblems.Count == 0, $"both apps and strings.json agree on the keys ({macKeys.Count} on Mac, {winKeys.Count} on Windows)", keyProblems);

string Rules(string language, long n) => win.Plural("alphabet.ruleCount", language, n);
Check(Rules("en", 1) == "1 rule" && Rules("en", 42) == "42 rules" && Rules("uz-Latn", 42) == "42 ta qoida"
      && Rules("ru", 1) == "1 правило" && Rules("ru", 3) == "3 правила" && Rules("ru", 5) == "5 правил"
      && Rules("ru", 11) == "11 правил" && Rules("ru", 21) == "21 правило" && Rules("ru", 42) == "42 правила",
      "counts: 1 rule, 42 rules, 3 правила, 11 правил, 21 правило");
Check(StringTable.Format("{0} → {1}", "{1}", "x") == "{1} → x" && StringTable.Format("{2}", "a") == "{2}",
      "filling in {0} leaves the filled-in text alone");
Check(win.Text("alphabet.add", "en") == "Add rule" && mac.Text("alphabet.add", "en") == "Add Rule"
      && mac.Text("menu.quit", "ru") == "Завершить Harf" && win.Text("menu.quit", "ru") == "Выйти из Harf"
      && win.Text("menu.quit", "xx") == "Quit Harf" && win.Text("no.such.key", "en") == "no.such.key",
      "a text marked for Mac or Windows replaces the shared one there; English fills in for an unknown language");
Check(StringTable.Match(new[] { "en-US", "uz-Cyrl-UZ" }) == "uz-Cyrl" && StringTable.Match(new[] { "en-US", "uz-UZ" }) == "uz-Latn"
      && StringTable.Match(new[] { "ru-RU", "en-US" }) == "ru" && StringTable.Match(new[] { "en-GB", "ru-RU" }) == "en"
      && StringTable.Match(new[] { "de-DE" }) == "en",
      "first language: Uzbek if the system lists it, else Russian or English, else English");
// Windows cuts a tray tooltip at 63 characters.
var longTips = (from id in languageIds from p in profiles
                let tip = StringTable.Format(win.Text("win.tray.on", id), p.Name)
                where tip.Length > 63 select $"{id}: {tip}").ToList();
Check(longTips.Count == 0 && languageIds.All(id => win.Text("win.tray.off", id).Length <= 63), "tray tooltips fit in 63 characters", longTips);

if (args.Length == 5)
{
    // Dictation (Core/Speech.cs): live recognition on recordings made by macOS voices, fed in microphone-sized pieces
    // and "typed" into a pretend screen the way Harf types, backspaces and all.
    var models = args[2];
    byte[] Read(string name) => File.ReadAllBytes(Path.Combine(models, name));
    var vad = Read("silero_vad.onnx");
    float[] Wav(string path)
    {
        // A WAVE file of 32-bit float samples (afconvert -d LEF32@16000 -c 1): its "data" chunk.
        var bytes = File.ReadAllBytes(path);
        int at = 12;
        while (at + 8 <= bytes.Length)
        {
            var id = Encoding.ASCII.GetString(bytes, at, 4);
            int size = BitConverter.ToInt32(bytes, at + 4);
            if (id == "data")
            {
                var samples = new float[size / 4];
                Buffer.BlockCopy(bytes, at + 8, samples, 0, samples.Length * 4);
                return samples;
            }
            at += 8 + size + (size & 1);
        }
        return new float[0];
    }
    var quiet = new float[8000];
    float[] Padded(float[] x) => quiet.Concat(x).Concat(quiet).ToArray();

    string Dictate(SpeechModel model, string languages, float[] audio, out bool typedWhileSpeaking, out List<string> switched)
    {
        using (var stream = new SpeechStream(model, languages))
        {
            var transcript = new LiveTranscript();
            var screen = new ScreenText();
            var pretend = new StringBuilder();
            bool live = false;
            var languagesSeen = new List<string>();
            void Apply(List<SpeechEvent> events, bool last)
            {
                languagesSeen.AddRange(events.Where(e => e.Type == "language").Select(e => e.Language));
                transcript.Apply(events);
                if (!screen.Update(transcript.Text, out int delete, out string insert)) return;
                pretend.Length -= delete;
                pretend.Append(insert);
                if (!last && pretend.Length > 0) live = true;
            }
            for (int at = 0; at < audio.Length; at += 1600)
                Apply(stream.Push(audio.Skip(at).Take(1600).ToArray()), false);
            Apply(stream.Finish(), true);
            typedWhileSpeaking = live;
            switched = languagesSeen;
            Check(pretend.ToString() == transcript.Text, $"{languages}: after the corrections the screen shows exactly the final text");
            return pretend.ToString();
        }
    }

    var english = Wav(args[3]);
    var russian = Wav(args[4]);
    using (var enru = new SpeechModel(Read("en-ru-uk.tzf"), vad))
    using (var uz = new SpeechModel(Read("uz.tzf"), vad))
    using (var detector = new LanguageDetector(Read("tinylid.bin"), vad, "uz", "en", "ru"))
    {
        Check(uz.Languages.Contains("uz-Latin-Russian") && uz.Languages.Contains("uz-Cyrl") && enru.Languages.Contains("ru"),
              $"models load: {string.Join(", ", uz.Languages)}; {string.Join(", ", enru.Languages)}");
        var text = Dictate(enru, Spoken.English.Languages(), Padded(english), out bool live, out _);
        Check(text.ToLowerInvariant().Contains("weather") && live, $"English, typed while speaking: '{text}'");
        text = Dictate(enru, Spoken.English.Languages(), Padded(english).Concat(Padded(russian)).ToArray(), out _, out var switched);
        Check(text.Contains("Привет") && text.ToLowerInvariant().Contains("weather") && switched.Contains("ru"),
              $"English then Russian in one dictation: '{text}'");
        text = Dictate(uz, Spoken.UzbekLatin.Languages(), new float[16000], out _, out _);
        Check(text.Length == 0, "a second of silence types nothing");
        Check(detector.Detect(Padded(english)) == "en" && detector.Detect(Padded(russian)) == "ru" && detector.Detect(new float[32000], true) == null,
              "the language detector tells English from Russian, and hears nothing in silence");
    }
    Check(Speaking.PlainLatin("Toşkent çoy öz ğalaba") == "Toshkent choy o'z g'alaba", "Uzbek Latin from tinyasr is spelled the usual way first");
    using (var detector = new LanguageDetector(Read("tinylid.bin"), vad, "uz", "en", "ru"))
        Check(detector.IsSurely("en", english) && !detector.IsSurely("en", russian) && !detector.IsSurely("en", new float[32000]),
              "an English sentence inside Uzbek dictation is recognized as English, a Russian one isn't");
    Check(SpeechWord.IsForeign("check") && SpeechWord.IsForeign("Show") && !SpeechWord.IsForeign("choy") && !SpeechWord.IsForeign("ruscha"),
          "a word with letters Uzbek Latin doesn't use keeps its spelling in dictation");
}

int total = tests.Count + 2 + checks;
Console.WriteLine($"\n{total - failures}/{total} passed");
return failures == 0 ? 0 : 1;
