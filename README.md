# Harf

**Oʻzbekcha** | [English](README.en.md) | [Русский](README.ru.md)

Oddiy inglizcha klaviaturada oʻzbekcha yozing. Harf harflarni yozish paytidayoq almashtiradi va **macOS** hamda **Windows** tizimlarida ishlaydi:

| Rejim | Siz yozasiz | Natija |
|---|---|---|
| **ЎЗ** Kirill | `choy`, `o'zbek`, `g'alaba`, `yo'l`, `ma'no`, `ekran` | чой, ўзбек, ғалаба, йўл, маъно, экран |
| **OʻZ** Lotin | `o'zbek`, `g'alaba`, `ma'no` | oʻzbek, gʻalaba, maʼno (toʻgʻri ʻ va ʼ belgilari bilan) |
| **ÖZ** Yangi alifbo | `o'zbek`, `shahar`, `choy`, `g'alaba` | özbek, şahar, çoy, ğalaba |

Harflar yozish paytida oʻzgaradi: kirill rejimida `c` darhol ц boʻladi, undan keyin bosilgan `h` esa uni ч ga aylantiradi.

**Ovoz bilan yozish** ham mumkin: Macda oʻng ⌥ Option, Windowsda oʻng Ctrl tugmasini bosib turing va oʻzbekcha, inglizcha yoki ruscha gapiring. Harf qaysi til ekanini oʻzi aniqlaydi va soʻzlaringizni gapirayotganingizda kursor turgan joyga yozadi, oʻzbekchasini siz tanlagan alifboda. Ovozingiz kompyuteringizdan tashqariga chiqmaydi.

## Yuklab olish

Windows uchun **Harf.exe** yoki Mac uchun **.dmg** faylini [soʻnggi relizdan](https://github.com/abdulbosit/harf/releases/latest) yuklab oling.

- **Windows:** Harf.exe faylini ishga tushiring. SmartScreen nashriyotchi nomaʼlum deb ogohlantirishi mumkin: **More info → Run anyway** tugmalarini bosing.
- **Mac:** .dmg faylini oching va **Harf** belgisini **Applications** papkasiga sudrab oʻtkazing. Dastur Apple tomonidan imzolangan va tekshirilgan (notarized), shuning uchun boshqa dasturlar kabi ochiladi.

Yoki quyida koʻrsatilganidek oʻzingiz yigʻing.

## Mac

```bash
mac/build.sh install
```

Bu buyruq dasturni yigʻadi, /Applications papkasiga nusxalaydi va ochadi. Buning uchun Xcode yoki Command Line Tools, ovozli yozish uchun esa [Rust](https://rustup.rs) kerak. Birinchi yigʻishda tinyasr manba kodi, uning oʻzbek hamda ingliz-rus modellari va til aniqlagichi (taxminan 75 MB) GitHubdan yuklab olinadi.

Birinchi ishga tushirishda xush kelibsiz oynasi sizni uch qadamdan olib oʻtadi: Accessibility ruxsatini berish (System Settings → Privacy & Security → Accessibility), alifbo tanlash va sinab koʻrish. Bu ruxsat Harf bosilgan tugmalarni koʻrishi va almashtirishi uchun kerak. Ruxsat berilmaguncha menyu satrida `⚠︎ Harf` koʻrinib turadi.

- Harf dasturini yoqish yoki oʻchirish uchun **oʻng ⌥ Option** tugmasining oʻzini bir marta bosing.
- Ovoz bilan yozish uchun **oʻng ⌥ Option** tugmasini yarim soniya bosib turing (pastga qarang) yoki tugmani ushlab turmasdan yozish uchun uni **ikki marta bosing**. Toʻxtatish uchun yana bir marta bosing.
- Belgilangan matnni boshqa alifboga oʻgirish uchun **⇧ Shift tugmasini bosib turib, oʻng ⌥ tugmasini bosing**: kirill lotinga, lotin kirillga oʻgiriladi. Menyu satridagi **Belgilangan matnni oʻgirish** bandi uchala alifbodan istalganiga oʻgiradi.
- Rejim tanlash yoki **Sozlamalar…** (⌘,) oynasini ochish uchun menyu satridagi belgini (`ЎЗ` / `OʻZ` / `ÖZ` / `EN`) bosing. Sozlamalarda alifbolaringiz va ularning qoidalari, **Tizimga kirishda Harf ochilsin** sozlamasi va qoidalar fayli bor.
- Apple Development sertifikatingiz boʻlsa, dastur shu sertifikat bilan imzolanadi va qayta yigʻilganda macOS Accessibility ruxsatini saqlab qoladi. Sertifikat boʻlmasa, dastur sertifikatsiz (ad-hoc) imzolanadi va har safar qayta yigʻilgandan keyin ruxsatni yana berish kerak boʻladi.

### Ovozli yozish

**Oʻng ⌥ Option** tugmasini bosib turing. Ekranning pastida til va ovozingizni koʻrsatuvchi kichik, tugma shaklidagi panel paydo boʻladi: gapiring, Harf soʻzlaringizni gapirayotganingizda kursor turgan joyga yozib boradi. Tugatgach, tugmani qoʻyib yuboring. Birinchi marta macOS Harf mikrofondan foydalanishiga ruxsat soʻraydi.

- Harf tilni oʻzi aniqlaydi: nutqingizning birinchi bir soniyasidan oʻzbekcha, inglizcha va ruschani ajratadi (tinyasr tarkibidagi tinylid yordamida), til aniqlanmaguncha panelda globus koʻrinadi. Soʻzlar til aniqlangach yozila boshlaydi. Buni chetlab oʻtish uchun tilni menyu satridagi **Ovozli yozish** bandida yoki Sozlamalar → Umumiy boʻlimida tanlang. Ovozli yozishni oʻsha yerda oʻchirib qoʻyish ham mumkin.
- Oʻzbekcha qaysi alifboda yozilishini ham oʻsha yerda tanlaysiz: lotin (oʻ gʻ ʼ), kirill yoki yangi alifbo (ö ğ ş ç).
- Harf soʻzni undan keyingi soʻz eshitilgach yozadi, odatda yarim soniya ichida. Har bir pauzada gapni tekshiradi va notoʻgʻri eshitilgan soʻzni tuzatadi.
- Nutq Macning oʻzida [tinyasr](https://github.com/dkaraush/tinyasr) yordamida taniladi: internet kerak emas, ovoz saqlanmaydi va hech qayerga yuborilmaydi. kotib.ai bilan birga oʻrgatilgan oʻzbek modeli standart sinovda (FLEURS) taxminan har oʻn soʻzdan birida xato qiladi, inglizcha va ruschada xato kamroq.
- Gapirayotganda tilni almashtirish mumkin. Oʻzbekcha gapirganda ruscha soʻzlar kirillda, inglizchalari lotinda yoziladi; inglizcha yoki ruschada esa har bir gap oʻz tilida yoziladi.
- Bitta yozuv 5 daqiqagacha davom etishi mumkin.
- Nutqni Harf ichidagi kichik yordamchi dastur taniydi. 10 daqiqa ovozli yozish boʻlmasa, u yopiladi, shuning uchun nutq modellari (100–200 MB xotira) siz faqat yozayotganingizda xotirani band qilmaydi.

`mac/build.sh test-speech` buyrugʻi macOS ovozlari aytgan inglizcha va ruscha gaplarda nutq qanday tanilishini tekshiradi.

### Yangilanishlar

Harf kuniga bir marta GitHubda yangi versiya bor-yoʻqligini tekshiradi va uni oʻrnatishni taklif qiladi. U .dmg faylini yuklab oladi, yangi Harf aynan shu dasturchi tomonidan imzolangani va Apple tomonidan tekshirilganini (notarized) tasdiqlaydi, eskisining oʻrniga qoʻyadi va qayta ochiladi. Tekshiruvda GitHubdan faqat eng soʻnggi versiya raqami soʻraladi. Buni Sozlamalar → Umumiy → Yangilanishlar boʻlimida oʻchirib qoʻyish mumkin.

### .dmg sifatida ulashish

```bash
mac/build.sh dmg   # → mac/dist/Harf-<versiya>.dmg (Apple silicon va Intel Maclarda ishlaydi)
```

.dmg faylini oching va **Harf** belgisini **Applications** papkasiga sudrab oʻtkazing.

macOS yuklab olingan dasturni faqat u **Developer ID** sertifikati bilan imzolangan va Apple tomonidan tekshirilgan (notarized) boʻlsagina ogohlantirishsiz ochadi. Aks holda odamlar ogohlantirish koʻradi va **System Settings → Privacy & Security → Open Anyway** orqali Harf dasturiga ruxsat berishi kerak boʻladi. Apple tekshiruvidan oʻtkazish uchun:

1. Xcode ichida sertifikatni bir marta yarating: **Settings → Accounts →** jamoangiz **→ Manage Certificates… → + → Developer ID Application**. Buni faqat jamoaning Account Holder aʼzosi qila oladi.
2. Tekshiruv xizmatiga kirish maʼlumotlarini bir marta saqlang. Buyruq dastur uchun maxsus parol (app-specific password) soʻraydi. Uni account.apple.com → Sign-In and Security sahifasida yaratasiz.
   ```bash
   xcrun notarytool store-credentials harf-notary --apple-id YOUR_APPLE_ID --team-id YOUR_TEAM_ID
   ```
3. Yigʻing:
   ```bash
   NOTARY_PROFILE=harf-notary mac/build.sh dmg
   ```

Developer ID imzosiga birinchi marta oʻtganingizda Harf uchun Accessibility ruxsatini yana bir marta berish kerak boʻladi.

Developer ID boʻlmasa, `ADHOC=1 mac/build.sh dmg` buyrugʻi bilan yigʻilgan nusxani ulashing. U sertifikatsiz imzolanadi. Apple Development sertifikati faqat oʻz Maclaringiz uchun: boshqa Maclar baribir ogohlantiradi, imzoda esa ismingiz yoziladi.

## Windows

**Harf.exe** faylini ishga tushiring. Bu bitta fayl: Windows 10 va 11 da ishlaydi, hech narsa oʻrnatish shart emas. Birinchi safar Windows SmartScreen nashriyotchi nomaʼlum deb ogohlantirishi mumkin: **More info → Run anyway** tugmalarini bosing. Soʻng xush kelibsiz oynasi alifbo tanlash, uni sinab koʻrish va belgini koʻz oldida saqlashga yordam beradi.

- Harf vazifalar panelining burchagida kichik `ЎЗ` / `OʻZ` / `ÖZ` / `EN` belgisi sifatida turadi. Windows 11 yangi belgilarni avval **^** ostiga yashiradi. Belgi doim koʻrinib turishi uchun Settings → Personalization → Taskbar → Other system tray icons boʻlimida Harf dasturini yoqing.
- Harf dasturini yoqish yoki oʻchirish uchun **oʻng Ctrl** tugmasining oʻzini bosing yoki **belgini sichqonchaning chap tugmasi bilan bosing**.
- Rejim tanlash yoki **Sozlamalar** oynasini ochish uchun **belgini oʻng tugma bilan bosing** (belgini ikki marta bosish ham sozlamalarni ochadi). Sozlamalarda alifbolaringiz va ularning qoidalari, **Harf Windows bilan birga ishga tushsin** sozlamasi va qoidalar fayli bor.
- Oddiy **English (US)** klaviatura tartibidan foydalaning. **US-International** tartibida `'` tugmasi «oʻlik tugma» (dead key) boʻlib qoladi va `o'`, `g'` birikmalari ishlamaydi.
- Administrator nomidan ishlayotgan dasturlarda harflar almashtirilmaydi, chunki Windows Harf dasturiga ularga yozishga ruxsat bermaydi.
- Ovoz bilan yozish uchun **oʻng Ctrl** tugmasini yarim soniya bosib turing yoki tugmani ushlab turmasdan yozish uchun uni **ikki marta bosing**, xuddi Macdagidek (yuqoridagi «Ovozli yozish» boʻlimiga qarang). Tilni yoki uni avtomatik aniqlashni, oʻzbekcha qaysi alifboda yozilishini tanlash uchun belgini oʻng tugma bilan bosing → **Ovozli yozish**. Harf.exe nutq modellarini oʻzida olib yuradi va birinchi ovozli yozishda ularni `%LOCALAPPDATA%\Harf\Speech` papkasiga ochadi. Ovozli yozish uchun Intel yoki AMD protsessorli 64 bitli Windows kerak, kompyuter dasturlariga esa mikrofondan foydalanishga ruxsat berilgan boʻlishi kerak (Settings → Privacy & security → Microphone).

Harf.exe faylini Windows, macOS yoki Linuxda [.NET SDK](https://dotnet.microsoft.com/download) yordamida oʻzingiz yigʻishingiz mumkin:

```bash
windows/build.sh        # → windows/dist/Harf.exe
windows/build.sh test   # umumiy yozish testlari (Windows mexanizmi uchun)
```

Ovozli yozish uchun tinyasr.dll faylini yigʻishga [Rust](https://rustup.rs), Windowsdan boshqa tizimlarda esa bogʻlovchi (linker) sifatida MinGW-w64 ham kerak (Macda `brew install mingw-w64`). Ularsiz Harf.exe ovozli yozishsiz yigʻiladi.

## Tillar

Harf menyulari va oynalari toʻrt tilda: Oʻzbekcha, Ўзбекча, Русский va English. Kompyuteringiz tillari roʻyxatida oʻzbek tili boʻlsa, Harf oʻzbekchada ochiladi. Aks holda rus yoki ingliz tilida ochiladi: roʻyxatda qaysi biri oldin tursa, oʻshanisida. Tilni xush kelibsiz oynasining yuqorisida yoki Sozlamalar → Umumiy boʻlimida oʻzgartirasiz. Bu siz yozadigan alifboga taʼsir qilmaydi.

Barcha matnlar `shared/strings.json` faylida: har bir matn uchun bitta yozuv, unda har bir til uchun qiymat bor. `"en@mac"` yoki `"ru@win"` kabi qiymat faqat shu tizimda ishlatiladi. Matnni tuzatish uchun faylni tahrirlang va dasturni qayta yigʻing. Til qoʻshish uchun uni `languages` roʻyxatiga qoʻshing va har bir yozuvga shu til uchun qiymat bering: testlar (`windows/build.sh test`) yetishmayotganlarini koʻrsatadi.

## Oʻz qoidalaringiz

Menyudan **Qoidalarni tahrirlash…** (Mac) yoki **Qoidalarni tahrirlash** (Windows) bandini tanlang. Har bir qoida tugma shaklida chizilgan: burchagida siz yozadigan harflar, oʻrtasida natija. Tugmani bosib qoidani oʻzgartiring yoki oʻchiring, yoki yangisini qoʻshing. Yuqoridagi sinov maydoni yozganingiz sari qoidalar qanday ishlashini koʻrsatadi, **Asl qoidalarni tiklash…** esa alifboni dastlabki holatiga qaytaradi. Sozlamalar oynasi oldinda turganda Harf yozuvingizga tegmaydi, shuning uchun qoidalarni oddiy lotin harflarida yozishingiz mumkin.

Qoidalar faylini qoʻlda ham tahrirlash mumkin. Ikkala dastur bir xil fayl formatidan foydalanadi va uni bir xil koʻrinishda saqlaydi:

- Mac: `~/Library/Application Support/Harf/profiles.json`
- Windows: `%APPDATA%\Harf\profiles.json` (Notepad dasturida ochiladi)

Harf oʻzgarishlarni saqlangandan keyin taxminan 2 soniya ichida qabul qiladi. Tahrirlash paytida Harf dasturini oʻchirib qoʻying, aks holda muharrirda yozganlaringiz ham almashtiriladi.

```json
"rules": { "sh": "ш", "ch": "ч", "c": "ц", "o'": "ў" }
```

- Eng uzun moslik ustun keladi, shuning uchun `s'h` → сҳ qoidasi `s` + `'` + `h` dan ustun.
- Harflarning katta-kichikligi saqlanadi: `sh`→ш, `Sh`→Ш, `SH`→Ш.
- `wordStart` va `afterVowel` qoidalari faqat oʻsha joylarda ishlaydi. Shu sababli `e` harfi *ekran* va *poeziya* soʻzlarida э, *men* soʻzida esa е boʻladi.
- ' ` ‘ ’ ʻ ʼ belgilarining barchasi bitta apostrof hisoblanadi.
- Istagancha profil qoʻshing. Har biri menyuda koʻrinadi.

### Standart kirill jadvali

a=а b=б d=д e=е/э f=ф g=г h=ҳ i=и j=ж k=к l=л m=м n=н o=о p=п q=қ r=р s=с t=т u=у v=в x=х y=й z=з **c=ц w=ў**, shuningdek sh=ш ch=ч o'=ў g'=ғ ya=я yu=ю yo=ё ye=е yo'=йў s'h=сҳ '=ъ.

Ruscha soʻzlar uchun: **i'=ы**, **''=ь** (ikkita apostrof), **sh''=щ** («yumshoq ш»). Masalan, `ri'ba` → рыба, `sentyabr''` → сентябрь, `sh''yotka` → щётка. `shch`, `sch` va `sh'` kabi birikmalar ataylab ishlatilmagan, chunki ular *ishchi*, *ruscha* va *mash'al* soʻzlarini buzadi.

## Loyiha tuzilishi

```
shared/profiles.json       standart qoidalar, ikkala dasturga ham joylangan
shared/typing-tests.json   ikkala dastur oʻtishi shart boʻlgan yozish testlari
shared/strings.json        menyu va oynalar matni har bir tilda, ikkala dasturga ham joylangan
mac/                       Swift tilidagi menyu satri dasturi      (mac/build.sh, mac/build.sh test, mac/build.sh test-speech)
mac/Speech/                uning nutqni taniydigan yordamchisi harf-speech, tinyasr bilan
shared/tinyasr.sh          ikkala dastur uchun tinyasr va modellarini yuklab oladi
windows/                   C# tilidagi vazifalar paneli dasturi    (windows/build.sh, windows/build.sh test)
```

Almashtirish mexanizmi ikki marta yozilgan: `mac/Sources/Engine.swift` va `windows/Core/Engine.cs`. Ikkalasi ham `shared/typing-tests.json` testlaridan oʻtishi shart, shuning uchun birini oʻzgartirsangiz, ikkinchisini ham oʻzgartiring va test qoʻshing.

## Maʼlum cheklovlar

- Parol maydonlarida Harf ishlamaydi.
- Harf harfni almashtirish uchun avval Backspace, keyin yangi harfni yuboradi. Avtomatik toʻldiradigan ayrim maydonlar, masalan brauzerning manzil satri, baʼzan buni chalkashtirib yuborishi mumkin.
- Kirill rejimida apostrof bilan tugagan soʻz oxiriga ъ qoʻyiladi, masalan yopuvchi `'` qoʻshtirnoqda.
- Windowsdagi ovozli yozish yangi va hozircha kam kompyuterlarda sinab koʻrilgan.
- Ovozli yozish oʻng ⌥ bosilgandan yarim soniya keyin boshlanadi, shuning uchun gapirishdan oldin panel chiqishini kuting.
- Soʻzni tuzatish uchun Harf unga qadar oʻchirib, qaytadan yozadi, shuning uchun pauzada gap oxiri bir lahza miltillashi mumkin.
- Yangi alifboda oʻzbekcha ovozli yozuv ichidagi butun inglizcha gaplar, shuningdek w yoki ch tarkibiga kirmagan c harfi bor soʻzlar inglizcha yozilishini saqlaydi. Oʻzbekcha gap ichidagi *she* kabi yakka inglizcha soʻz baribir *şe* boʻlib qolishi mumkin.
- Belgilangan matnni oʻgirish nusxalash va qoʻyish orqali ishlaydi: ular ishlaydigan har joyda ishlaydi va oddiy matn qoʻyadi.

## Litsenziya

Harf — erkin dastur, [GNU General Public License v3.0 yoki undan keyingi versiyasi](LICENSE) asosida tarqatiladi. Ovozli yozish [tinyasr](https://github.com/dkaraush/tinyasr) va uning modellaridan foydalanadi, ular ham shu litsenziya ostida. tinyasr, Silero VAD va oʻrgatish maʼlumotlari haqida [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) faylida yozilgan.
