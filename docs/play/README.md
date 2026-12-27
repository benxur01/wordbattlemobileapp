# Google Play'ga birinchi yuklash

Kalitdan ichki sinovgacha (Internal testing) qadamlar. Bu papkada:

| Fayl | Nima |
|---|---|
| [`listing.md`](listing.md) | do'kon sahifasi matnlari: inglizcha, ruscha, o'zbekcha |
| [`data-safety.md`](data-safety.md) | Console shakllariga javoblar va isbotlari |
| [`account-deletion.md`](account-deletion.md) | email orqali kelgan o'chirish so'roviga javob berish tartibi |
| `icon-512.png` | do'kon ikonkasi, 512×512 |
| `feature-graphic.png` | 1024×500 banner |
| `screenshot-1…6-*.png` | telefon skrinshotlari, 1080×1920 |

## Ikonka

Yashil «W» va ko'k «B» harflari, orasida sariq chaqmoq. Manbasi bitta:
[`tool/icon/icon.svg`](../../tool/icon/icon.svg). Do'kon ikonkasi ham, telefon
(Android, iOS) va brauzerdagi ikonkalar ham undan chiziladi — qayta chizish
pastda. `icon-512.png` ataylab to'liq kvadrat: burchaklarini Play o'zi kesadi.

## Qadamlar

### 1. Upload kaliti (bir marta)

```bash
tool/make_upload_key.sh
```

Parolni o'zingiz o'ylab topasiz. Kalit `~/wordbattle-keys/upload-keystore.jks`
ga, sozlama `android/key.properties` ga yoziladi (git'ga tushmaydi). Oxirida
SHA-1 va SHA-256 chiqadi. **Kalit va parolning nusxasini boshqa ishonchli joyda
saqlang.**

Domen hali bo'lmasa, yana ikkita kalit kerak: server manzilini imzolaydigan
asosiy va zaxira kalit. Ular **build'dan oldin** yaratiladi
([`tool/tunnel/`](../../tool/tunnel/README.md)):

```bash
tool/tunnel/make_address_key.sh
tool/tunnel/make_address_key.sh ~/wordbattle-keys/address-key-spare.pem
```

### 2. Server

Ilova ichiga server manzili yozib qo'yiladi, shuning uchun u avval tayyor
bo'lsin ([o'rnatish qo'llanmasi](../../backend/deploy/QOLLANMA.md)):

- `https://` bilan ochilsin va **manzili o'zgarmasin**. Vaqtinchalik tunnel
  manzili o'zgarsa, o'rnatilgan ilova ishlamay qoladi va yangi versiya yuklash
  kerak bo'ladi — agar u `WB_ADDRESS_URL` va `WB_ADDRESS_KEYS` bilan qurilmagan
  bo'lsa (3-qadam).
- `LEGAL_CONTACT_EMAIL` va `LEGAL_OPERATOR_NAME` haqiqiy qiymatda bo'lsin. Aks
  holda `/privacy`, `/terms` va `/delete-account` da o'rinbosar manzil chiqadi.

### 3. App bundle

Hozir, domen yo'q va server tunnel orqasida ekan, ilovaga manzil yozilgan
faylning o'rni ham, undagi imzoni tekshiradigan ochiq kalitlar ham beriladi
([`tool/tunnel/`](../../tool/tunnel/README.md) uni yangilab turadi). Kalitsiz
qurilgan ilova faylga qaramaydi va tunnel almashgach ishlamay qoladi. `WB_LINK_HOST` va `wbLinkHost` tashlab ketiladi — turnir
havolalari o'sha paytdagi server manziliga qaraydi, brauzerda ochiladi va tunnel
almashguncha ishlaydi:

```bash
KEYS="$(cat ~/wordbattle-keys/address-key.pub),$(cat ~/wordbattle-keys/address-key-spare.pub)"
flutter build appbundle --release \
  --build-number=1 \
  --obfuscate --split-debug-info="$HOME/wordbattle-symbols/1" \
  --dart-define=WB_API=https://<hozirgi-tunnel-manzili> \
  --dart-define=WB_ADDRESS_URL=https://raw.githubusercontent.com/benxur01/wordbattlemobileapp/server-address/server.json \
  --dart-define=WB_ADDRESS_KEYS="$KEYS"
```

Domen bor bo'lsa (`WB_ADDRESS_URL` va `WB_ADDRESS_KEYS` siz):

```bash
ORG_GRADLE_PROJECT_wbLinkHost=<domen> flutter build appbundle --release \
  --build-number=1 \
  --obfuscate --split-debug-info="$HOME/wordbattle-symbols/1" \
  --dart-define=WB_API=https://<domen> \
  --dart-define=WB_LINK_HOST=<domen>
```

Natija: `build/app/outputs/bundle/release/app-release.aab`.

- **versionCode har yuklashda o'sishi shart**: `--build-number=2`, `3`, … yoki
  `pubspec.yaml` dagi `version: 1.0.0+1` ning `+` dan keyingi soni. Bir marta
  yuklangan raqam qayta qabul qilinmaydi.
- `--split-debug-info` papkasidagi belgilar har bir yuklangan versiya uchun
  saqlansin (papka nomi — build raqami) va repoga qo'shilmasin: xato hisoboti
  faqat o'shalar bilan o'qiladi.
- `--target-platform` bermang: usiz uchala protsessor turi ham paketga tushadi.

### 4. Play Console: ilova va ichki sinov

Ilovaning paket nomi (application id) — `uz.wordbattle.app`. **Birinchi
yuklashdan keyin uni o'zgartirib bo'lmaydi**: boshqa nom Play uchun boshqa ilova.

1. **Create app**: nom va til `listing.md` dan, Game, Free.
2. **Testing → Internal testing → Create new release**: `.aab` ni yuklang. Play
   App Signing'ga rozi bo'ling (Google o'z imzo kalitini yaratadi).
3. **Testers**: 100 tagacha email qo'shing, so'ng taklif havolasini yuboring.

Ichki sinov uchun do'kon sahifasi va Data safety to'liq to'ldirilishi shart emas.

### 5. Google orqali kirish

Play'dan o'rnatilgan ilova upload kaliti bilan emas, **Google'ning kaliti** bilan
imzolanadi. Uning barmoq izi ro'yxatda bo'lmasa, Google orqali kirish faqat
Play'dan o'rnatganlarda ishlamaydi.

1. Play Console → **App signing** sahifasidan «App signing key certificate» ning
   SHA-1 ini oling.
2. Google Cloud Console → Credentials → **Create credentials → OAuth client ID →
   Android**: package `uz.wordbattle.app`, shu SHA-1. Bitta client'ga
   bitta SHA-1 yoziladi, shuning uchun bu **alohida yangi client**. Debug
   kalitning SHA-1 i uchun (kompyuterdan o'rnatib sinashga) va upload kaliti
   uchun ham `uz.wordbattle.app` bilan alohida client oching: client paket
   nomiga bog'langan, eski nom bilan ochilgani ishlamaydi.
3. OAuth ilovasi «Testing» holatida bo'lsa, sinovchilarni **Audience → Test
   users** ga qo'shing yoki uni e'lon qiling.
4. Domen bo'lsa, o'sha sahifadagi SHA-256 ni serverning `ASSETLINKS_SHA256` iga
   yozing.

Ilova kodida va build'da hech narsa o'zgarmaydi. Bungacha sinovchilar taxallus
va parol bilan kiraveradi.

### 6. Ochiq chiqarishdan oldin

- `data-safety.md` dagi **[EGASI]** va **[YURIST]** belgilari yopilsin.
- Store listing: matnlar va rasmlar. Privacy policy: `https://<domen>/privacy`,
  akkaunt o'chirish: `https://<domen>/delete-account`.
- 2023-yil 13-noyabrdan keyin ochilgan **shaxsiy** dasturchi akkauntida Google
  avval yopiq sinovni [talab qiladi](https://support.google.com/googleplay/android-developer/answer/14151465):
  kamida 12 sinovchi, uzluksiz 14 kun. Ichki sinov bunga hisoblanmaydi.

## Rasmlarni qayta chizish

```bash
export FLUTTER_ROOT=<flutter papkasi>
flutter test --no-pub tool/play_store_pictures.dart   # banner va skrinshotlar
flutter test --no-pub tool/app_icon.dart              # ikonka, hamma o'lchamda
```

Skrinshotlar ilovaning o'z ekranlaridan chiziladi va shu papkaga yoziladi.
Ikonka `android/`, `ios/`, `web/` va shu papkaga yoziladi, ko'rib chiqish uchun
`build/screens/icon-check.png` ham chiqadi. Skriptlar `tool/` da turgani uchun
oddiy `flutter test` ularni ishga tushirmaydi. Reaksiyalar
uchun Noto Color Emoji shrifti kerak; u boshqa joyda bo'lsa, yo'lini
`WB_EMOJI_FONT` bilan bering. Taxalluslar o'ylab topilgan.
