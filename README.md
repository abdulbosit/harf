# Harf

Type Uzbek on a normal English keyboard. Harf converts your letters as you type, on **macOS** and **Windows**:

| Mode | You type | You get |
|---|---|---|
| **ЎЗ** Cyrillic | `choy`, `o'zbek`, `g'alaba`, `yo'l`, `ma'no`, `ekran` | чой, ўзбек, ғалаба, йўл, маъно, экран |
| **OʻZ** Latin | `o'zbek`, `g'alaba`, `ma'no` | oʻzbek, gʻalaba, maʼno (the proper ʻ and ʼ) |
| **ÖZ** New alphabet | `o'zbek`, `shahar`, `choy`, `g'alaba` | özbek, şahar, çoy, ğalaba |

Letters change as you type: in Cyrillic mode `c` shows ц straight away, and an `h` right after it turns it into ч.

## Download

Get **Harf.exe** for Windows or the **.dmg** for Mac from the [latest release](https://github.com/abdulbosit/harf/releases/latest).

- **Windows:** run Harf.exe. SmartScreen may warn that it's from an unknown publisher: click **More info → Run anyway**.
- **Mac:** open the .dmg and drag **Harf** onto **Applications**. The app isn't notarized by Apple yet, so macOS blocks it the first time: open **System Settings → Privacy & Security** and click **Open Anyway**. After an update you have to allow Accessibility for Harf again.

Or build it yourself, as described below.

## Mac

```bash
mac/build.sh install
```

This builds the app, copies it to /Applications and opens it. You need Xcode or the Command Line Tools.

On first launch a welcome window walks you through three steps: allowing Accessibility access (System Settings → Privacy & Security → Accessibility), choosing an alphabet, and trying it out. Harf needs that access to see and change your key presses. The menu bar shows `⚠︎ Harf` until you allow it.

- **Tap right ⌥ Option** on its own to turn Harf on or off.
- Click the menu bar badge (`ЎЗ` / `OʻZ` / `ÖZ` / `EN`) to pick a mode or open **Settings…** (⌘,): your alphabets and their rules, **Open Harf when you log in**, and the rules file.
- If you have an Apple Development certificate, the build is signed with it, and macOS keeps the Accessibility permission when you rebuild. Without one the build is signed ad-hoc, and you have to allow it again after each rebuild.

### Sharing it as a .dmg

```bash
mac/build.sh dmg   # → mac/dist/Harf-<version>.dmg (works on Apple silicon and Intel Macs)
```

Open the .dmg and drag **Harf** onto **Applications**.

macOS only opens a downloaded app without complaint if it's signed with a **Developer ID** certificate and notarized by Apple. Without that, people get a warning and have to allow Harf in **System Settings → Privacy & Security → Open Anyway**. To notarize:

1. Create the certificate once in Xcode: **Settings → Accounts →** your team **→ Manage Certificates… → + → Developer ID Application**. Only the team's Account Holder can do this.
2. Save your notarization login once. It asks for an app-specific password, which you create at account.apple.com → Sign-In and Security.
   ```bash
   xcrun notarytool store-credentials harf-notary --apple-id YOUR_APPLE_ID --team-id YOUR_TEAM_ID
   ```
3. Build:
   ```bash
   NOTARY_PROFILE=harf-notary mac/build.sh dmg
   ```

The first time you switch to Developer ID signing, you'll have to allow Accessibility for Harf once more.

Without a Developer ID, share a build made with `ADHOC=1 mac/build.sh dmg`. It is signed with no certificate. An Apple Development certificate is only for your own Macs: other Macs warn about it just the same, and the signature carries your name.

## Windows

Run **Harf.exe**. It's a single file that runs on Windows 10 and 11 with nothing to install. The first time, Windows SmartScreen may warn that it's from an unknown publisher: click **More info → Run anyway**. A welcome window then helps you choose an alphabet, try it, and keep the icon in sight.

- Harf lives in the taskbar corner as a small `ЎЗ` / `OʻZ` / `ÖZ` / `EN` icon. On Windows 11, new icons start out hidden behind the **^**. To keep it visible, turn on Harf under Settings → Personalization → Taskbar → Other system tray icons.
- **Tap right Ctrl** on its own, or **left-click the icon**, to turn Harf on or off.
- **Right-click the icon** to pick a mode or open **Settings** (also a double-click on the icon): your alphabets and their rules, **Start Harf with Windows**, and the rules file.
- Use the ordinary **English (US)** keyboard layout. **US-International** turns `'` into a dead key, which breaks the `o'` and `g'` combos.
- Apps running as administrator don't get converted, because Windows blocks Harf from typing into them.

To build Harf.exe yourself, on Windows, macOS or Linux with the [.NET SDK](https://dotnet.microsoft.com/download):

```bash
windows/build.sh        # → windows/dist/Harf.exe
windows/build.sh test   # shared typing tests against the Windows engine
```

## Languages

Harf's menus and windows come in Oʻzbekcha, Ўзбекча, Русский and English. It starts in Uzbek if your computer lists Uzbek among its languages, otherwise in Russian or English, whichever comes first. Change it at the top of the welcome window or in Settings → General. This is separate from the alphabet you type in.

All the texts live in `shared/strings.json`, one entry per text with a value for each language. A value such as `"en@mac"` or `"ru@win"` is used on that system only. To fix a wording, edit the file and rebuild. To add a language, add it to `languages` and give every entry a value for it: the tests (`windows/build.sh test`) list anything missing.

## Your own rules

Choose **Edit Rules…** (Mac) or **Edit rules** (Windows) from the menu. Each rule is drawn as a key: what you type in the corner, what you get in the middle. Click a key to change or delete it, or add a new one. A test field at the top shows what your rules do as you type, and **Restore original rules** puts an alphabet back the way it shipped. While Settings is in front, Harf leaves your typing alone, so you can type rules in plain Latin.

You can also edit the rules file by hand. Both apps use the same file format, and save it in the same layout:

- Mac: `~/Library/Application Support/Harf/profiles.json`
- Windows: `%APPDATA%\Harf\profiles.json` (opens in Notepad)

Harf picks up changes within about 2 seconds of saving. Turn Harf off while you edit, or your typing in the editor gets converted too.

```json
"rules": { "sh": "ш", "ch": "ч", "c": "ц", "o'": "ў" }
```

- The longest match wins, so `s'h` → сҳ beats `s` + `'` + `h`.
- Case is copied: `sh`→ш, `Sh`→Ш, `SH`→Ш.
- `wordStart` and `afterVowel` rules only apply at those spots. That's how `e` becomes э in *ekran* and *poeziya* but е in *men*.
- The keys ' ` ‘ ’ ʻ ʼ all count as the same apostrophe.
- Add as many profiles as you like. Each one shows up in the menu.

### The default Cyrillic map

a=а b=б d=д e=е/э f=ф g=г h=ҳ i=и j=ж k=к l=л m=м n=н o=о p=п q=қ r=р s=с t=т u=у v=в x=х y=й z=з **c=ц w=ў**, plus sh=ш ch=ч o'=ў g'=ғ ya=я yu=ю yo=ё ye=е yo'=йў s'h=сҳ '=ъ.

For Russian words: **i'=ы**, **''=ь** (two apostrophes), **sh''=щ** ("soft ш"). For example `ri'ba` → рыба, `sentyabr''` → сентябрь, `sh''yotka` → щётка. Combos like `shch`, `sch` and `sh'` are avoided on purpose, because they'd break *ishchi*, *ruscha* and *mash'al*.

## Project layout

```
shared/profiles.json       default rules, built into both apps
shared/typing-tests.json   typing tests both apps must pass
shared/strings.json        menus and windows in each language, built into both apps
mac/                       Swift menu bar app   (mac/build.sh, mac/build.sh test)
windows/                   C# tray app          (windows/build.sh, windows/build.sh test)
```

The conversion engine exists twice: `mac/Sources/Engine.swift` and `windows/Core/Engine.cs`. Both must pass `shared/typing-tests.json`, so if you change one, change the other and add a test.

## Known limits

- Password fields are skipped.
- Harf replaces letters by sending Backspace and then the new letter. A few autocomplete fields, such as a browser's address bar, can occasionally mix that up.
- A word that ends in an apostrophe gets ъ in Cyrillic mode, for example a closing `'` quote.
