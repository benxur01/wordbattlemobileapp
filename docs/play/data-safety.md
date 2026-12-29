# Play Console shakllari: tavsiya etilgan javoblar

Javoblar koddan olingan, yonida isboti bor. Shaklni Console'da ilova egasi
to'ldiradi va to'g'riligiga o'zi javob beradi. **[EGASI]** — sizning qaroringiz
yoki tekshiruvingiz kerak; **[YURIST]** — yurist tasdiqlashi kerak.

Yo'llar qisqartirilgan: `server/` = `backend/src/main/java/uz/wordbattle/`,
`migration/` = `backend/src/main/resources/db/migration/`.

Data safety shakli faqat **Internal testing** dagi ilovadan
[talab qilinmaydi](https://support.google.com/googleplay/android-developer/answer/10787469).
Closed testing yoki undan keyingi bosqichdan oldin to'ldirilishi shart.

## 1. Data safety: umumiy savollar

| Savol | Javob | Isbot |
|---|---|---|
| Ilova foydalanuvchi ma'lumotini to'playdi yoki ulashadimi? | Ha | quyidagi jadval |
| Uzatishda hammasi shifrlanadimi? | Ha | `android/app/src/main/AndroidManifest.xml` (`usesCleartextTraffic="false"`); `lib/api/rest_transport.dart` release build'da `http://` manzilni rad etadi; `lib/api/api_config.dart` HTTPS'da soketni `wss` qiladi |
| Akkaunt yaratish usullari | Username and password; OAuth (Google) | `lib/screens/onboarding1_screen.dart`, `server/auth/AuthController.java` |
| Akkauntni o'chirish havolasi | `https://<domen>/delete-account` | `server/site/LegalController.java`. Ilovada: Profil → «Akkauntni o'chirish» |
| Akkauntni o'chirmasdan ma'lumotning bir qismini o'chirish | Yo'q (**[EGASI]**: xat orqali bajarsangiz «Ha» deyish mumkin) | alohida funksiya yo'q |
| Mustaqil xavfsizlik tekshiruvi | Yo'q | — |

**[EGASI]** «Uzatishda shifrlanadi» javobi serverga ham bog'liq: HTTPS'ni
server oldidagi proxy beradi, pochta esa `MAIL_STARTTLS=true` (standart) bilan
ketsin. Render'da HTTPS'ni Render beradi, server bilan Supabase bazasi orasidagi
aloqa esa sertifikat tekshirilgan holda shifrlanadi (`sslmode=verify-full`, usiz server
ishga tushmaydi: `server/config/SupabaseDatabaseGuard.java`).

## 2. Data safety: ma'lumot turlari

«Ulashish» (shared) hammasida **Yo'q**: hosting va pochta provayderi sizning
nomingizdan ishlaydi (service provider), Google orqali kirishni va turnir yoki
so'zni ulashishni foydalanuvchining o'zi boshlaydi. Google'dan ma'lumot olinadi,
unga o'yin ma'lumoti yuborilmaydi. Bepul sinov hostingida
([`backend/deploy/render`](../../backend/deploy/render/QOLLANMA.md)) bular Render
(server), Supabase (baza) — ikkalasi Frankfurtda — va aloqa o'tadigan Cloudflare;
`/privacy` 4-bo'limida nomma-nom yozilgan. **[YURIST]** Ular bilan shartnoma (DPA)
shu ta'rifga mosligini tasdiqlating.

| Play turi | To'planadimi | Majburiymi | Maqsad | Isbot |
|---|---|---|---|---|
| Personal info → Name | Ha: taxallus va Google profil ismi | Majburiy | App functionality, Account management | `server/user/User.java` (`nickname`, `display_name`), `server/auth/GoogleAuthService.java` |
| Personal info → Email address | Ha: parol bilan ro'yxatdan o'tganda kiritiladi, parolni tiklash uchun saqlanadi. Google emaili ham, uning biror qismi ham saqlanmaydi. Tasdiqlangan manzilni administrator ham ko'radi — murojaat egasini tekshirish uchun | Majburiy (parol yo'lida) | App functionality, Account management | `AuthController.RegisterRequest`, `migration/V18__verified_recovery_email.sql`, `GoogleAuthService.GoogleUser` |
| Personal info → User IDs | Ha: akkaunt raqami va Google identifikatori | Majburiy | App functionality, Account management | `User.googleSubject`, `migration/V3__google_identity.sql` |
| Messages → Other in-app messages | Ha, **ephemeral**: jangdagi chat raqibga yetkaziladi, bazaga yozilmaydi | Ixtiyoriy | App functionality | `server/match/DuelService.java`, `TeamDuelService.java`; migratsiyalarda chat jadvali yo'q |
| App activity → App interactions | Ha: janglar, natijalar, reyting, turnirlar, do'stlar, bloklashlar, oxirgi faollik vaqti; reytingli jangda javoblar odam ulgurmaydigan tezlikda kelgan bo'lsa, shu haqdagi raqamlar (30 kun) | Majburiy | App functionality; Fraud prevention, security, and compliance | `migration/V1__init.sql`, `V11__tournaments.sql`, `V15__team_duels.sql`, `V17__blocks_and_reports.sql`, `V23__pace_of_answers.sql` |
| App activity → Other user-generated content | Ha: jangda aytilgan va saqlab qo'yilgan so'zlar, turnir nomi, shikoyat izohi | Ixtiyoriy | App functionality; Fraud prevention, security, and compliance | `match_words`, `V19__favorite_words.sql`, `tournaments.name`, `user_reports.details` |
| App info and performance → Crash logs, Diagnostics | Yo'q | — | — | `pubspec.yaml` da crash yoki analitika paketi yo'q |
| Location | Yo'q | — | — | Manifestda joylashuv ruxsati yo'q. Serverda `city` maydoni bor, lekin ilovada uni kiritadigan joy yo'q (`ApiClient.setCity` ni hech kim chaqirmaydi). **[EGASI]** shahar kiritish qo'shilsa, Approximate location «Ha» bo'ladi |
| Device or other IDs | Yo'q | — | — | reklama identifikatori yoki qurilma ID'si o'qilmaydi. Kirish cheklovi uchun server telefonga tasodifiy belgi beradi: u qurilmadan olinmagan, faqat telefonda turadi (`server/auth/DeviceTokens.java`) |
| Photos, Contacts, Audio, Files, Calendar, Health, Financial, Web browsing | Yo'q | — | — | Manifestda faqat `INTERNET`; yig'ilgan ilovada kutubxonalardan `USE_BIOMETRIC` va `USE_FINGERPRINT` ham bor, ilova ulardan foydalanmaydi |

IP manzil kirishga urinishlarni cheklash uchun faqat xotirada turadi, jurnalga
yozilmaydi (`server/auth/AuthRateLimiter.java`; Caddy jurnalidan ham olib
tashlangan — `backend/deploy/caddy/Caddyfile`). Render va Cloudflare uni o'z
tarmog'i uchun qayta ishlashi mumkin. Undan joylashuv aniqlanmaydi.

### O'chirish va saqlash

O'chirish darhol bajariladi (`server/user/AccountDeletionService.java`,
`User.anonymise`). Janglar tarixi nomsiz yozuvda qoladi, shikoyatlar va
moderatsiya jurnali xavfsizlik uchun saqlanadi. Jurnalda administrator
almashtirgan taxallus matni qoladi (`AdminUserService.rename`). Ilovasiz, email
orqali so'ralganda ayni ishni administrator paneldan bajaradi
(`AdminUserService.delete`); jurnalda uning sababi taxallus, ism va emailsiz
qoladi. Tartibi: [`account-deletion.md`](account-deletion.md). To'liq ro'yxat
`/delete-account` sahifasida. Zaxira nusxalar ko'pi bilan 14 kun turadi
(`backend/deploy/backup.sh`, `backend/deploy/render/backup.sh`). **[YURIST]** Bu yozuvlar uchun kodda muddat yo'q.

## 3. Reklama

**Ilovada reklama bormi? — Yo'q.** `pubspec.yaml` da reklama SDK yo'q,
manifestda `AD_ID` ruxsati yo'q. Advertising ID savoliga ham «Yo'q».

## 4. Content rating (IARC so'rovnomasi)

| Savol | Javob | Isbot |
|---|---|---|
| Toifa | Game | — |
| Zo'ravonlik, qo'rqinchli yoki jinsiy mazmun, giyohvandlik | Yo'q | so'z o'yini, bunday tasvir yo'q |
| Haqoratli so'zlar | **[EGASI]** Ilovaning o'z matnida yo'q, lekin o'yinchi jangda lug'atdagi odobsiz inglizcha so'zni ayta oladi va raqib uni ko'radi; bot bunday so'z aytmaydi. Ehtiyot javob — «Ha, kamdan-kam» | `THIRD_PARTY.md`, `backend/src/main/resources/words/bot-excluded-en.txt` |
| Foydalanuvchilar o'zaro muloqot qiladimi | Ha: jangdagi chat va reaksiyalar | `DuelService.java` |
| Joylashuv boshqalarga ko'rsatiladimi | Yo'q | 2-bo'lim |
| Ilova ichida xarid, pul tikish, tasodifiy sovg'alar | Yo'q | to'lov paketi yo'q; `terms.html`, 4-bo'lim |

## 5. Target audience

- **Tavsiya:** 13–15, 16–17, 18+. 13 yoshdan kichiklar belgilanmaydi:
  `backend/src/main/resources/legal/privacy.html` 6-bo'limi xizmat 13 yoshga
  to'lmaganlarga mo'ljallanmaganini aytadi.
- **[EGASI]** Rang-barang ko'rinish bolalarni jalb qilishi mumkinmi degan savol
  chiqadi. Tavsifda 13+ yozilgan, rasmlarda bolalar yo'q.
- **[YURIST]** Ilova yoshni so'ramaydi va tekshirmaydi. O'zbekistonda va ilova
  chiqadigan mamlakatlarda 13–17 yoshlilar uchun ota-ona roziligi kerakmi?

## 6. Foydalanuvchi mazmuni va moderatsiya

| Talab | Bor | Isbot |
|---|---|---|
| Shartlarga rozilik | Akkaunt ochishda, usiz yaratilmaydi | `lib/widgets/terms_consent.dart`, `migration/V20__no_shows_consent_and_rated_limit.sql` |
| Taqiqlangan mazmun qoidalari | `/terms`, 2 va 3-bo'lim | `backend/src/main/resources/legal/terms.html` |
| Ilovada shikoyat | Jang, chat va profildan | `lib/widgets/player_actions.dart`, `server/moderation/ReportService.java` |
| Ilovada bloklash | Ha, ikki tomonga ta'sir qiladi | `server/moderation/BlockService.java` |
| Filtr | Taxallus, chat va turnir nomida | `server/moderation/OffensiveLanguage.java` |
| Choralar | Admin panel: shikoyatlar navbati, akkauntni bloklash, taxallusni almashtirish, so'rov bo'yicha o'chirish | `server/admin/AdminController.java` |

**[EGASI]** Shartlarda shikoyat «odatda 24 soat ichida» ko'riladi deyilgan. Buni
kim har kuni qiladi?

## 7. App access

**All or some functionality is restricted** ni tanlang: ilovaning hammasi
akkaunt ichida. Tekshiruvchi uchun:

- **[EGASI]** Alohida sinov akkaunti oching: ilovada taxallus, email va parol
  bilan ro'yxatdan o'ting. Taxallus va parolni **faqat Play Console'ga** yozing,
  repoga yoki hujjatga emas.
- Ko'rsatma matni (inglizcha, Console'ga):

```text
Sign in with the nickname and password above ("Kirish" on the first screen). No code or email confirmation is needed. The interface is in Uzbek.
To play without another person: "Bot bilan jang" → "Tanlash" → start. Type an English word that begins with the highlighted letter.
Report and block: the flag button during a duel with a person, or the three dots beside a player in "Do'stlar".
Account deletion: "Profil", bottom of the page, "Akkauntni o'chirish".
```

- Server tekshiruv davomida ishlab turishi kerak.
