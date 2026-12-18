import Foundation

// Runs shared/typing-tests.json against shared/profiles.json, typing key by key
// through TypingSession and checking what ends up on screen.
// Then checks that Strings.swift reads strings.json the way the Windows app does.
// Usage: harf-tests <profiles.json> <typing-tests.json> <strings.json>

struct TypingTest: Decodable {
    let profile: String
    let type: String
    let expect: String
    let allPassThrough: Bool?
}

struct TypingTestsFile: Decodable {
    let tests: [TypingTest]
}

let args = CommandLine.arguments
guard args.count == 4 else {
    print("usage: harf-tests <profiles.json> <typing-tests.json> <strings.json>")
    exit(2)
}
let profiles = try JSONDecoder().decode(ProfilesFile.self, from: Data(contentsOf: URL(fileURLWithPath: args[1]))).profiles
let tests = try JSONDecoder().decode(TypingTestsFile.self, from: Data(contentsOf: URL(fileURLWithPath: args[2]))).tests

var failures = 0
for test in tests {
    guard let profile = profiles.first(where: { $0.id == test.profile }) else {
        failures += 1
        print("FAIL  unknown profile \(test.profile)")
        continue
    }
    let session = TypingSession(engine: Transliterator(profile: profile))
    var screen: [Character] = []
    var retyped = false
    for ch in test.type {
        if ch == "⌫" {
            session.backspace()
            if !screen.isEmpty { screen.removeLast() }
        } else if ch == " " {
            session.reset() // Space is a word breaker in the keyboard hook
            screen.append(ch)
        } else {
            switch session.type(ch) {
            case .passThrough:
                screen.append(ch)
            case let .replace(deleteCount, insert):
                retyped = true
                screen.removeLast(min(deleteCount, screen.count))
                screen.append(contentsOf: insert)
            }
        }
    }
    let got = String(screen)
    if got != test.expect {
        failures += 1
        print("FAIL  \(test.profile): \(test.type) → \(got)   expected \(test.expect)")
    } else if test.allPassThrough == true && retyped {
        failures += 1
        print("FAIL  \(test.profile): \(test.type) retyped keys that should pass through")
    } else {
        print("ok    \(test.profile): \(test.type) → \(got)")
    }
}
// Translations: Strings.swift must read strings.json and behave like windows/Core/Strings.cs.
// (The Windows tests check the file itself: every language present, keys both apps use.)
setenv("HARF_STRINGS", args[3], 1)
var checks = 0
func check(_ ok: Bool, _ what: String) {
    checks += 1
    print((ok ? "ok    " : "FAIL  ") + what)
    if !ok { failures += 1 }
}
func rules(_ language: String, _ count: Int) -> String {
    Strings.current = language
    return trPlural("alphabet.ruleCount", count)
}

check(Strings.languages.map(\.id) == ["uz-Latn", "uz-Cyrl", "ru", "en"] && Strings.keys.count > 100,
      "strings.json loads: \(Strings.keys.count) texts in \(Strings.languages.map(\.name).joined(separator: ", "))")
check(rules("en", 1) == "1 rule" && rules("en", 42) == "42 rules" && rules("uz-Latn", 42) == "42 ta qoida"
      && rules("ru", 1) == "1 правило" && rules("ru", 3) == "3 правила" && rules("ru", 5) == "5 правил"
      && rules("ru", 11) == "11 правил" && rules("ru", 21) == "21 правило" && rules("ru", 42) == "42 правила",
      "counts: 1 rule, 42 rules, 3 правила, 11 правил, 21 правило")
check(Strings.format("{0} → {1}", ["{1}", "x"]) == "{1} → x" && Strings.format("{2}", ["a"]) == "{2}",
      "filling in {0} leaves the filled-in text alone")
check(Strings.text("alphabet.add", in: "en") == "Add Rule" && Strings.text("menu.quit", in: "ru") == "Завершить Harf"
      && Strings.text("menu.quit", in: "xx") == "Quit Harf" && Strings.text("no.such.key", in: "en") == "no.such.key",
      "a text marked for Mac replaces the shared one; English fills in for an unknown language")
check(Strings.match(["en-US", "uz-Cyrl-UZ"]) == "uz-Cyrl" && Strings.match(["en-US", "uz-UZ"]) == "uz-Latn"
      && Strings.match(["ru-RU", "en-US"]) == "ru" && Strings.match(["en-GB", "ru-RU"]) == "en"
      && Strings.match(["de-DE"]) == "en",
      "first language: Uzbek if the system lists it, else Russian or English, else English")
Strings.current = "ru"
let sentence = trAround("mac.try.toggleHint")
check(sentence.before == "Клавиша" && sentence.after.hasPrefix("переключает") && tr("key.a11y", "sh", "ш").contains("sh"),
      "a sentence splits around the key drawn inside it")

// Converting written text between the alphabets (Sources/Convert.swift), with the shipped rules.
let converter = AlphabetConverter(cyrillic: Transliterator(profile: profiles.first { $0.id == "cyrillic" }!),
                                  newAlphabet: Transliterator(profile: profiles.first { $0.id == "new-latin" }!))
let conversions: [(String, UzbekAlphabet, String)] = [
    ("Ўзбекистон пойтахти Тошкент шаҳри", .latin, "Oʻzbekiston poytaxti Toshkent shahri"),
    ("ШАҲАР, Шаҳар, шаҳар", .latin, "SHAHAR, Shahar, shahar"),
    ("Ер, ер, поезд, ёғоч, юлдуз, Яшил", .latin, "Yer, yer, poyezd, yogʻoch, yulduz, Yashil"),
    ("цирк, милиция, маъно, Исҳоқ, сентябрь", .latin, "sirk, militsiya, maʼno, Isʼhoq, sentyabr"),
    ("қишлоқ хўжалиги ғалаба", .latin, "qishloq xoʻjaligi gʻalaba"),
    ("Oʻzbekiston poytaxti Toshkent shahri", .cyrillic, "Ўзбекистон пойтахти Тошкент шаҳри"),
    ("maʼno, gʻalaba, yoʻl, ekran", .cyrillic, "маъно, ғалаба, йўл, экран"),
    ("Oʻzbekiston, choy, Shahar, gʻalaba", .new, "Özbekiston, çoy, Şahar, ğalaba"),
    ("Özbekiston, çoy, Şahar, ğalaba, Ishoq", .latin, "Oʻzbekiston, choy, Shahar, gʻalaba, Isʼhoq"),
    ("Тошкент шаҳри", .new, "Toşkent şahri"),
    ("Özbekiston, çoy", .cyrillic, "Ўзбекистон, чой"),
]
for (text, target, expected) in conversions {
    let got = converter.convert(text, to: target)
    check(got == expected, "convert to \(target.rawValue): \(text) → \(got)" + (got == expected ? "" : " (expected \(expected))"))
}
check(SpeechWord.isForeign("check") && SpeechWord.isForeign("Show") && SpeechWord.isForeign("Coca-Cola,")
      && !SpeechWord.isForeign("choy") && !SpeechWord.isForeign("ruscha") && !SpeechWord.isForeign("shahar")
      && !SpeechWord.isForeign("Тошкент"), "a word with letters Uzbek Latin doesn't use keeps its spelling in dictation")
check(AlphabetConverter.alphabet(of: "Тошкент, OK") == .cyrillic && AlphabetConverter.alphabet(of: "Toshkent") == .latin
      && AlphabetConverter.alphabet(of: "Toşkent") == .new, "tells which alphabet a text is in")

let total = tests.count + checks
print("\n\(total - failures)/\(total) passed")
exit(failures == 0 ? 0 : 1)
