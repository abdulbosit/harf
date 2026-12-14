# Harf

**Oʻzbekcha** | [English](README.en.md) | [Русский](README.ru.md)

Oddiy inglizcha klaviaturada oʻzbekcha yozing. Harf harflarni yozish paytidayoq almashtiradi va **macOS** hamda **Windows** tizimlarida ishlaydi:

| Rejim | Siz yozasiz | Natija |
|---|---|---|
| **ЎЗ** Kirill | `choy`, `o'zbek`, `g'alaba`, `yo'l`, `ma'no`, `ekran` | чой, ўзбек, ғалаба, йўл, маъно, экран |
| **OʻZ** Lotin | `o'zbek`, `g'alaba`, `ma'no` | oʻzbek, gʻalaba, maʼno (toʻgʻri ʻ va ʼ belgilari bilan) |
| **ÖZ** Yangi alifbo | `o'zbek`, `shahar`, `choy`, `g'alaba` | özbek, şahar, çoy, ğalaba |

Harflar yozish paytida oʻzgaradi: kirill rejimida `c` darhol ц boʻladi, undan keyin bosilgan `h` esa uni ч ga aylantiradi.

## Yuklab olish

Windows uchun **Harf.exe** yoki Mac uchun **.dmg** faylini [soʻnggi relizdan](https://github.com/abdulbosit/harf/releases/latest) yuklab oling.

- **Windows:** Harf.exe faylini ishga tushiring. SmartScreen nashriyotchi nomaʼlum deb ogohlantirishi mumkin: **More info → Run anyway** tugmalarini bosing.
- **Mac:** .dmg faylini oching va **Harf** belgisini **Applications** papkasiga sudrab oʻtkazing. Dastur Apple tomonidan imzolangan va tekshirilgan (notarized), shuning uchun boshqa dasturlar kabi ochiladi.

Yoki quyida koʻrsatilganidek oʻzingiz yigʻing.

## Mac

```bash
mac/build.sh install
```

Bu buyruq dasturni yigʻadi, /Applications papkasiga nusxalaydi va ochadi. Buning uchun Xcode yoki Command Line Tools kerak.

Birinchi ishga tushirishda xush kelibsiz oynasi sizni uch qadamdan olib oʻtadi: Accessibility ruxsatini berish (System Settings → Privacy & Security → Accessibility), alifbo tanlash va sinab koʻrish. Bu ruxsat Harf bosilgan tugmalarni koʻrishi va almashtirishi uchun kerak. Ruxsat berilmaguncha menyu satrida `⚠︎ Harf` koʻrinib turadi.

- Harf dasturini yoqish yoki oʻchirish uchun **oʻng ⌥ Option** tugmasining oʻzini bir marta bosing.
- Rejim tanlash yoki **Sozlamalar…** (⌘,) oynasini ochish uchun menyu satridagi belgini (`ЎЗ` / `OʻZ` / `ÖZ` / `EN`) bosing. Sozlamalarda alifbolaringiz va ularning qoidalari, **Tizimga kirishda Harf ochilsin** sozlamasi va qoidalar fayli bor.
- Apple Development sertifikatingiz boʻlsa, dastur shu sertifikat bilan imzolanadi va qayta yigʻilganda macOS Accessibility ruxsatini saqlab qoladi. Sertifikat boʻlmasa, dastur sertifikatsiz (ad-hoc) imzolanadi va har safar qayta yigʻilgandan keyin ruxsatni yana berish kerak boʻladi.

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

Harf.exe faylini Windows, macOS yoki Linuxda [.NET SDK](https://dotnet.microsoft.com/download) yordamida oʻzingiz yigʻishingiz mumkin:

```bash
windows/build.sh        # → windows/dist/Harf.exe
windows/build.sh test   # umumiy yozish testlari (Windows mexanizmi uchun)
```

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
mac/                       Swift tilidagi menyu satri dasturi      (mac/build.sh, mac/build.sh test)
windows/                   C# tilidagi vazifalar paneli dasturi    (windows/build.sh, windows/build.sh test)
```

Almashtirish mexanizmi ikki marta yozilgan: `mac/Sources/Engine.swift` va `windows/Core/Engine.cs`. Ikkalasi ham `shared/typing-tests.json` testlaridan oʻtishi shart, shuning uchun birini oʻzgartirsangiz, ikkinchisini ham oʻzgartiring va test qoʻshing.

## Maʼlum cheklovlar

- Parol maydonlarida Harf ishlamaydi.
- Harf harfni almashtirish uchun avval Backspace, keyin yangi harfni yuboradi. Avtomatik toʻldiradigan ayrim maydonlar, masalan brauzerning manzil satri, baʼzan buni chalkashtirib yuborishi mumkin.
- Kirill rejimida apostrof bilan tugagan soʻz oxiriga ъ qoʻyiladi, masalan yopuvchi `'` qoʻshtirnoqda.
