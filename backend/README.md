# Word Battle — backend

Realtime 1v1 English word-chain server for the Word Battle app.
Java 21 · Spring Boot 4.2 · PostgreSQL · WebSocket · Glicko-2.

Every rule that decides a duel lives here: the turn timer, word validation,
who won and what it did to the ratings. The app only renders what the server
sends — a modified client can send whatever it likes and gets a rejection.

---

## Ishga tushirish

### Docker (tavsiya etiladi)

```bash
cp .env.example .env
# .env ichida JWT_SECRET ni to'ldiring:  openssl rand -base64 48
docker compose up --build
```

API: `http://localhost:8080` · WebSocket: `ws://localhost:8080/ws?token=…`

### Lokal (o'zingizdagi Postgres bilan)

```bash
createdb wordbattle
export DB_URL=jdbc:postgresql://localhost:5432/wordbattle
export DB_USER=wordbattle DB_PASSWORD=wordbattle
export JWT_SECRET="$(openssl rand -base64 48)"
export DEV_LOGIN_ENABLED=true          # faqat ishlab chiqish uchun

./mvnw spring-boot:run
```

Testlar:

```bash
./mvnw test
```

Hech narsa o'rnatish shart emas. Testlarning aksariyati H2 da ishlaydi;
migratsiya testlariga haqiqiy PostgreSQL kerak va u o'zi ko'tariladi — Docker
bo'lsa Testcontainers, bo'lmasa ichki (embedded) server. Pastdagi
[Testlar](#testlar) bo'limiga qarang.

---

## Konfiguratsiya

| Env | Nima uchun | Standart |
|---|---|---|
| `DB_URL`, `DB_USER`, `DB_PASSWORD` | PostgreSQL ulanishi. `*.supabase.com` bo'lsa, `sslmode=verify-full` va `public` dan boshqa `DB_SCHEMA` shart: usiz server ko'tarilmaydi (`SupabaseDatabaseGuard`) | `localhost:5432/wordbattle` |
| `DB_SCHEMA` | Jadvallar turadigan sxema. Yo'q bo'lsa, Flyway birinchi startda yaratadi. Keyin almashtirilsa, server bo'sh sxemada boshidan boshlaydi | `public` |
| `DB_POOL_MAX`, `DB_POOL_MIN_IDLE` | Bazaga ulanishlar soni: ko'pi bilan / bo'sh turganda | `20` / `5` |
| `JWT_SECRET` | Tokenlarni imzolash va adminlarning kod ilovasi kalitini shifrlash. **Kamida 32 bayt. Standart qiymat yo'q** — berilmasa server ko'tarilmaydi. Almashsa, hamma qaytadan kiradi va adminlar [kod ilovasini qayta ulaydi](#ikki-bosqichli-kirish) | — |
| `SPRING_PROFILES_ACTIVE` | Prodda `prod` qiling: shunda namunaviy yoki bo'sh `DB_PASSWORD` (`DatabasePasswordGuard`), `DEV_LOGIN_ENABLED=true` (`DevLoginGuard`) yoki SMTP sozlamalari yo'q holatda (`RecoveryMailConfigurationGuard`) server ko'tarilmaydi. Bo'sh qolsa va baza boshqa mashinada (yoki compose'da) bo'lsa, server har startda ogohlantiradi (`DeploymentWarnings`); `dev` qiymati uni o'chiradi | bo'sh |
| `CORS_ALLOWED_ORIGINS` | Brauzer origin'lari (vergul bilan). Bo'sh bo'lsa CORS umuman yo'q — telefon ilovasiga kerak emas | bo'sh |
| `TIME_ZONE` | Streak, kunlik so'z va bir juftlikning kunlik reytingli janglari qaysi kun bo'yicha almashadi | `Asia/Tashkent` |
| `WS_FRAMES_PER_SECOND` / `WS_FRAME_BURST` | Soketdagi freym cheklovi (bitta o'yinchiga) | `20` / `40` |
| `AUTH_ATTEMPTS_PER_MINUTE` / `AUTH_ATTEMPT_BURST` | login, ro'yxatdan o'tish va parol tiklash endpointlariga urinishlar cheklovi (bitta manzilga): daqiqasiga / birdaniga. Qolgan cheklovlar — [pastda](#himoya-cheklovlari) | `10` / `20` |
| `ADMIN_LOCAL_ONLY` | `true` bo'lsa `/api/admin/**` faqat server turgan mashinaning o'zidan ochiladi — [Admin panel](#admin-panel)ga qarang | `false` |
| `ADMIN_SECOND_FACTOR` | Admin panel kirishdan tashqari telefondagi ilovaning 6 xonali kodini ham so'raydi — [Ikki bosqichli kirish](#ikki-bosqichli-kirish)ga qarang. `false` qilsangiz, administratorning parolini bilgan odam hamma akkauntni boshqaradi; server buni har startda yozadi | `true` |
| `ADMIN_SECOND_FACTOR_RESET_USER_ID` | Telefon ham, zaxira kodlar ham yo'qolganda: startda shu `users.id` ning ikkinchi bosqichini **bir marta** o'chiradi — [tartibi](#hammasi-yoqolsa) | bo'sh |
| `LOG_FILE`, `LOG_CONSOLE` | Jurnal fayli (10 MB dan bo'linadi, jami 100 MB dan oshmaydi) va ekranga chiqadigan jurnal darajasi. Docker jurnalni o'zi aylantiradi — unda kerak emas. Chiqishi faylga yo'naltirilgan serverda (`java -jar … > server.log`) fayl cheksiz o'sadi: o'rniga `LOG_FILE=/yo'l/server.log LOG_CONSOLE=OFF` bering | bo'sh / `TRACE` |
| `FORWARD_HEADERS_STRATEGY` | Mijoz manzili qayerdan olinadi — yuqoridagi cheklov shu manzil bo'yicha. `native` ni **faqat** server oldida reverse proxy turganda qiling — pastga qarang | `none` |
| `TRUSTED_PROXIES` | `native` da qaysi manzillar proxy deb ishoniladi: `private` (xususiy, loopback, link-local), `cloudflare` (o'shalar va Cloudflare'ning ochiq diapazonlari) yoki vergul bilan CIDR ro'yxati | `private` |
| `JWT_TTL` | Token amal qilish muddati (ISO-8601) | `P30D` |
| `GOOGLE_WEB_CLIENT_ID` | Google **Web** OAuth client ID — ilovadagi `ApiConfig.googleServerClientId` bilan bir xil bo'lishi shart. Ataylab bo'sh qiymat berilsa Google login o'chadi | loyihaning o'z Web client ID si (`application.yml` dagi `238943789457-…`) |
| `DEV_LOGIN_ENABLED` | `/api/auth/dev` ni yoqadi — **prodda hech qachon**: `prod` profilida `true` bo'lsa server ko'tarilmaydi (`DevLoginGuard`) | `false` |
| `ADMIN_BOOTSTRAP_USER_ID` | Startda shu `users.id` ga admin roli beriladi — birinchi adminni yaratishning yagona yo'li. Bo'sh bo'lsa hech kimga berilmaydi | bo'sh |
| `ASSETLINKS_SHA256` | Android release sertifikati(lari)ning SHA-256 barmoq izlari, vergul bilan (`AA:BB:…`, `keytool` chiqargan shaklda). `/.well-known/assetlinks.json` shulardan yig'iladi — pastdagi [Turnirlar](#turnirlar)ga qarang. Bo'sh bo'lsa fayl bo'sh ro'yxat `[]` | bo'sh |
| `APP_STORE_URL` | Ilovaning do'kondagi sahifasi (`https://…`). `/t/{id}` sahifasidagi «Uni o'rnating» havolasi shunga olib boradi. Bo'sh bo'lsa havola o'rnida ilova hali do'konda yo'qligi yoziladi | bo'sh |
| `LEGAL_CONTACT_EMAIL` | `/privacy`, `/terms` va `/delete-account` sahifalaridagi aloqa manzili — o'yinchilar ma'lumotlari va akkaunt o'chirish haqida shu yerga yozadi, javob muddati ko'pi bilan 30 kun | `support@example.uz` (o'rinbosar) |
| `LEGAL_OPERATOR_NAME` | O'sha sahifalarda xizmatni boshqaruvchi sifatida ko'rsatiladigan nom (MChJ yoki YaTT) | `Word Battle` (o'rinbosar) |
| `MAIL_HOST`, `MAIL_PORT`, `MAIL_USERNAME`, `MAIL_PASSWORD`, `MAIL_FROM` | Ro'yxatdan o'tish emailini tasdiqlash va parolni tiklash kodlarini yuboradigan SMTP. `prod` profilida host/from, port va yoqilgan auth uchun login/parol majburiy; yo'q bo'lsa server ishga tushmaydi. Qiymatlarni repoga emas, deploy secret'lariga kiriting | host/login/parol/from bo'sh; port `587` |
| `MAIL_REQUIRED` | `false` — `prod` server `MAIL_HOST` siz ham ko'tarilsin (pochta chiqarmaydigan hosting uchun): kodlar yuborilmaydi, ilova buni o'yinchiga aytadi | `true` |
| `MAIL_SMTP_AUTH`, `MAIL_STARTTLS` | SMTP autentifikatsiyasi va STARTTLS | `true` / `true` |
| `API_BIND_ADDRESS` | Host'da HTTP port qaysi manzilga publish qilinadi. Reverse proxy bilan xavfsiz standart `127.0.0.1`; faqat LAN development'da `0.0.0.0` qiling | `127.0.0.1` |
| `PORT` | HTTP porti | `8080` |

`docker compose` bilan faqat `docker-compose.yml` dagi `api.environment` ro'yxatida
sanalgan o'zgaruvchilar konteynerga yetib boradi — `.env` ni compose o'qiydi,
server emas. `API_BIND_ADDRESS` bundan mustasno: u faqat host port mapping'iga
ta'sir qiladi va konteynerga uzatilmaydi.

Emailni tasdiqlash va parolni tiklash ishlab chiqarishda ishlashi uchun SMTP
sozlamalarini kiriting. Sozlamalar bo'lmasa o'yin va ro'yxatdan o'tish ishlay
beradi, ammo kod yuborilmaydi; parol hisoblari emailni keyin Profil bo'limidan
bog'lashi mumkin. Parolni tiklash so'rovi akkaunt bor-yo'qligini oshkor qilmaydi.

**Reverse proxy ortida.** `FORWARD_HEADERS_STRATEGY=none` (standart) da mijoz
manzili — TCP ulanishning o'zi, `X-Forwarded-For` o'qilmaydi: server oldida
hech narsa bo'lmasa bu sarlavhani faqat mijozning o'zi yozgan bo'ladi va har
urinishda yangi manzil yozib, cheklovni chetlab o'tardi. Server oldida nginx
yoki balanser turgan bo'lsa esa hamma o'yinchi proxy'ning bitta manzilida,
bitta cheklovni bo'lishadi — shunda `native` qiling. (`prod` profilida `none`
qolgan bo'lsa server buni startda logga yozadi, lekin ishga tushaveradi:
oldida proxy bor-yo'qligini o'zi bila olmaydi.) Tomcat'ning
`RemoteIpValve` i manzilni `X-Forwarded-For` dan oladi, lekin faqat ulanish
ishonchli proxy'dan kelganda: standart bo'yicha xususiy, loopback yoki
link-local manzil (Docker tarmog'idagi nginx konteyneri ham shunga kiradi).
Sarlavha oxiridan o'qiladi va birinchi begona manzil mijozniki deb olinadi. Shuning
uchun ochiq manzilli proxy ham (masalan, Cloudflare) `TRUSTED_PROXIES` da bo'lishi kerak,
aks holda uning ortidagilar bitta cheklovni bo'lishadi. Har ikki holda
ham API porti faqat proxy orqali ochiq bo'lsin — masalan,
`docker-compose.yml` ning standart sozlamasi `"127.0.0.1:8080:8080"`.
Compose ichidagi proxy uchun host port publish qilish shart emas; u API'ga
Compose tarmog'idagi `api:8080` manzili orqali ulanishi mumkin.

LAN'dagi telefon bilan development qilishda `backend/.env` ichida
`API_BIND_ADDRESS=0.0.0.0` qiling. Production'da bu qiymatni ochiq qoldirmang.

O'yin qoidalari `application.yml` dagi `wordbattle.duel` va
`wordbattle.matchmaking` bo'limlarida: navbat 15 s, so'z kamida 3 harf,
9 ta so'z — g'alaba, chaqiruv 12 s da so'nadi. Shu yerda yana:

- `wordbattle.tournament.match-deadline` (`PT24H`) va
  `wordbattle.tournament.global.match-deadline` (`PT45M`) — tayyor turnir jangi
  o'yinchilarini qancha kutishi. Global turnirda besh bosqich bir oqshomga
  sig'ishi va dushanba 08:00 da ochiladigan keyingisini to'sib qo'ymasligi
  kerak;
- `wordbattle.rating.rated-duels-per-pair-per-day` (`3`) — bir juftlikning bir
  kunda nechta jangi reytingga ta'sir qilishi;
- `wordbattle.rating.rated-friend-duels-per-day` (`3`) — bitta o'yinchining
  chaqiruv orqali o'ynagan janglaridan bir kunda nechtasi reytingga ta'sir
  qilishi, kim bilan bo'lishidan qat'i nazar. 2v2 da jamoani chaqirib bo'lmaydi,
  shuning uchun u yerda do'stlar maydonning ikki tomonida turgan jang sanaladi;
- `wordbattle.rating.rated-tournament-duels-per-day` (`4`) — bitta o'yinchining
  o'yinchilar tuzgan turnirlardagi janglaridan (1v1 va 2v2 birga) bir kunda
  nechtasi reytingga ta'sir qilishi. Admin va Global turnirlarda bu chek yo'q;
- `wordbattle.presence.silence-limit` (`PT65S`) — ulanishi ochiq, lekin shuncha
  vaqt jim turgan o'yinchi onlayn hisoblanmaydi (ilova har 25 soniyada `ping`
  yuboradi, shuning uchun 50 soniyadan kam qilmang). Ulanish yopilmaydi;
- `wordbattle.presence.away-grace` (`PT10S`) — ilova ekrandan shuncha vaqtgacha
  ketgan bo'lsa ham turnir jangi boshlanaveradi.

### Himoya cheklovlari

Hammasi `application.yml` dagi `wordbattle.protection` da. Oddiy o'yinda hech
biriga duch kelinmaydi. `0` — cheklov o'chirilgan. Xotirada, cheklangan sondagi
akkaunt va manzil uchun saqlanadi: joy tugasa, eng kam «qarzdor»i birinchi
unutiladi, shuning uchun yangi manzil yoki taxallus o'ylab topib o'z cheklovini
unuttirib bo'lmaydi. Server qayta ishga tushsa, sanoq boshidan boshlanadi
(turnirlar soni bundan mustasno — u bazadan sanaladi). IPv6 manzilning faqat
birinchi 64 biti hisobga olinadi. Hisob **manzil** bo'yicha yuritiladigan joyda
`FORWARD_HEADERS_STRATEGY` to'g'ri bo'lishi shart, aks holda hamma o'yinchi
bitta manzilda bo'lib qoladi.

| Nima | Sozlama | Env | Standart | Oshsa |
|---|---|---|---|---|
| So'rov hajmi | `requests.max-body` | `MAX_REQUEST_BODY` | `32KB` | `413 payload_too_large`, tanasi o'qilmaydi |
| Tananing kelish vaqti | `requests.body-timeout` | — | `PT15S` | `408 request_timeout` |
| REST, bitta akkaunt | `requests.per-account-*` | `REQUESTS_PER_ACCOUNT_PER_SECOND` / `…_BURST` | soniyasiga `20`, birdaniga `100` | `429 too_many_requests` |
| REST, bitta manzil | `requests.per-address-*` | `REQUESTS_PER_ADDRESS_PER_SECOND` / `…_BURST` | soniyasiga `100`, birdaniga `500` | `429 too_many_requests` |
| Soket ochish, akkaunt | `handshakes.per-account-*` | `WS_CONNECTS_PER_ACCOUNT_PER_MINUTE` / `…_BURST` | daqiqasiga `20`, birdaniga `20` | handshake'ga `429` |
| Soket ochish, manzil | `handshakes.per-address-*` | `WS_CONNECTS_PER_ADDRESS_PER_MINUTE` / `…_BURST` | daqiqasiga `600`, birdaniga `400` | handshake'ga `429` |
| Soket kadrlari | `wordbattle.limits.*` | `WS_FRAMES_PER_SECOND` / `WS_FRAME_BURST` | `20` / `40` | `too_many_frames`; qayta ulanish yangi hisob ochmaydi |
| Noto'g'ri parol, bitta akkaunt | `sign-in.failures-per-account`, `failure-window` | `LOGIN_FAILURES_PER_ACCOUNT`, `LOGIN_FAILURE_WINDOW` | `10`, so'ng har 15 daqiqada `10` | `429 too_many_attempts` |
| Noto'g'ri parol, akkauntga avval kirgan bitta telefon | (o'sha ikkalasi), `sign-in.device-token-lifetime` | — | o'ziniki `10`, umumiysidan alohida; `P180D` | `429 too_many_attempts` |
| Noto'g'ri tiklash kodi, bitta email | (o'sha ikkalasi) | | | `429 too_many_attempts` |
| Ro'yxatdan o'tish, bitta manzil | `sign-in.registrations-per-address-per-hour` | `REGISTRATIONS_PER_ADDRESS_PER_HOUR` | soatiga `200` | `429 too_many_registrations` |
| Google bilan kirish, bitta manzil | `sign-in.google-*` | `GOOGLE_SIGN_INS_PER_MINUTE`, `GOOGLE_SIGN_IN_BURST` | daqiqasiga `120`, birdaniga `300` | `429 too_many_attempts` |
| Kodli xat, bitta pochta qutisi | `mail.codes-per-address-*` | `MAIL_CODES_PER_ADDRESS_PER_HOUR` / `…_PER_DAY` | soatiga `3`, kuniga `5` | `429 recovery_code_limit`; parol tiklashda javob o'zgarmaydi, xat ketmaydi |
| Kodli xatlar, jami | `mail.codes-per-day` | `MAIL_CODES_PER_DAY` | kuniga `500` | xat ketmaydi, jurnalda ogohlantirish |
| Tugamagan turnirlar, bitta tashkilotchi | `play.unfinished-tournaments` | — | `3` | `409 too_many_tournaments` |
| Yangi turnirlar | `play.tournaments-per-day` | — | sutkada `10` | `429 tournament_limit` |
| Bitta o'yinchini bitta turnirga taklif | `play.tournament-invites-per-player-per-day` | — | sutkada `3` | `429 tournament_invite_limit` |
| Do'stlik so'rovlari | `play.friend-requests-per-day` | — | sutkada `50` | `429 friend_request_limit` |
| Rad etilgandan keyin qayta chaqirish | `play.pause-after-refusal` | — | `PT15S` | `invite_refused`; javobsiz chaqiruv turganda — `invite_pending` |
| Qidiruv, bot jangi, chaqiruv | `play.games-per-minute`, `game-burst` | — | daqiqasiga `20`, birdaniga `40` | `too_many_games` |

Admin yaratgan turnirlar va admin takliflari sanalmaydi. Kimdir ataylab xato
parol yuborib, umumiy hisobni tugatib tura oladi, lekin bu akkauntga avval
kirilgan telefonga ta'sir qilmaydi — [qurilma tokeni](#qurilma-tokeni)ga
qarang. Kirib turgan o'yinchidan parol qayta so'ralganda (email yoki parolni
almashtirish) ham faqat uning o'z xatolari sanaladi. To'silib qolishi mumkin
bo'lgani — akkauntga hali kirilmagan yangi telefon: unda parolni email orqali
tiklash hisobni darhol ochadi.

### Dasturga o'ynatayotganlar

Reytingli (1v1 va 2v2, odamga qarshi) jang tugagach server har bir o'yinchining
javob vaqtlariga qaraydi (`moderation/Pace`, `PaceService`). Ikki belgi bor:
**tez** — so'zlarning kamida 80% ida bir harfga 80 ms dan oshmagan; **bir xil** —
javob vaqtlari o'rtachasidan 5% dan kam chetlashgan. Faqat shunday janglarning
raqamlari `pace_signs` ga yoziladi. Oxirgi 30 kunda kamida 4 ta shunday jangi
bo'lgan va ular reytingli janglarining kamida choragini tashkil qilgan o'yinchi
admin panelining «Shubhali tezlik» bo'limida chiqadi. **Boshqa hech narsa
bo'lmaydi**: na ban, na reyting, na o'yinchiga xabar. Odamdek kutib javob
beradigan dastur sezilmaydi. Chegaralar va ularning asosi —
`wordbattle.protection.pace` (`application.yml`); o'zgartirsangiz `PaceTest` ni
ishga tushiring. `min-duels: 0` hammasini o'chiradi.

Tomcat'ning o'z chegaralari (sarlavha hajmi, sekin mijozni kutish, ulanishlar soni)
`application.yml` dagi `server.tomcat` da. Matndagi U+0000 va yarim belgi
(juftsiz surrogat) JSON'da, manzilda va soket kadrlarida bitta joyda `400 bad_text` /
`bad_request` / `bad_frame` bilan rad etiladi: PostgreSQL uni qabul qilmaydi. Kutilmagan xato jurnalga
birinchi marta to'liq, keyin esa faqat soni bilan yoziladi (`RepeatedFailures`).

---

## Autentifikatsiya

1. Ro'yxatdan o'tishda ilova `/api/auth/register` ga taxallus, email va parol
   yuboradi; email kod orqali tasdiqlanmaguncha tiklash uchun ishlatilmaydi.
   Yangi akkaunt — shu yo'lda ham, Google bilan birinchi kirishda ham — faqat
   `acceptedTerms: true` bilan ochiladi: foydalanish shartlari va maxfiylik
   siyosatiga rozilik. Usiz hech narsa yaratilmaydi, javob `400 terms_required`.
   Vaqti `users.terms_accepted_at` da qoladi; V20 dan oldingi akkauntlarda u
   bo'sh va ular avvalgidek kiraveradi.
   Keyin tasdiqlash yoki yangilash Profil bo'limidan qilinadi. Kirishda ilova
   `/api/auth/login` ga taxallus/parol yuboradi. Google yo'lida ilova Google
   Sign-In'dan `idToken` olib `/api/auth/google` ga yuboradi.
2. Google tokenining imzosini server Google'ning ochiq kalitlari bilan tekshiradi (RS256, JWK set
   keshlanadi), `iss` va `aud` (Web client ID) ni solishtiradi, muddati
   o'tganini rad etadi, so'ng JWT qaytaradi.
3. Barcha keyingi so'rovlar: `Authorization: Bearer <token>`.
   WebSocket ham xuddi shu header bilan ulanadi — token URL'ga tushsa, u proxy
   va balanser loglarida qolib ketadi. Brauzer WS handshake'ida header qo'ya
   olmagani uchun `?token=<jwt>` shakli ham qabul qilinadi (faqat web build).
   O'yinning web build'i bo'lmasa `WS_TOKEN_IN_QUERY=false` qiling.
4. Yangi parol: kamida 8 ta belgi, harf va raqam, taxallusning o'zi emas va
   `auth/common-passwords.txt` dagi eng ko'p uchraydigan parollardan emas
   (`password_too_short`, `password_too_simple`, `password_is_nickname`,
   `password_too_common`). Eski parollar bilan avvalgidek kiriladi.
5. Tiklash emailini o'rnatish yoki almashtirish uchun token yetarli emas — joriy
   parol ham kerak: aks holda o'g'irlangan token akkauntni butunlay olib qo'yardi.
   Email almashsa, eski tasdiqlangan manzilga xabar boradi.

Token yaroqsiz bo'lsa API `401` qaytaradi — ilova shu holatda foydalanuvchini
onboarding'ga qaytarishi kerak.

### Tokenni bekor qilish

Har bir token `gen` da chiqarilgan paytdagi `users.token_generation` ni olib
yuradi, va har bir so'rovda shu raqam qatordagisi bilan solishtiriladi:

- `POST /api/auth/logout` hisoblagichni bittaga oshiradi → o'sha akkauntning
  **barcha** tokenlari o'sha zahoti o'ladi (tokenning o'ziga emas, akkauntga
  bog'langan — bir qurilmadan chiqish hammasidan chiqaradi). Ochiq turgan soket
  ham yopiladi: token faqat ulanish paytida tekshiriladi, demak ochiq soket
  aks holda ishlayverardi. Davom etayotgan jang shu zahoti taslim hisoblanadi —
  uzilish uchun beriladigan kutish vaqti bunga tegishli emas;
- parol tiklanganda (`/api/auth/password-reset/complete`) ham aynan shunday:
  tokenlar o'ladi, soket yopiladi;
- parol almashtirilganda (`PUT /api/users/me/password`) ham shunday, faqat
  so'rovni yuborgan qurilma javobda yangi token oladi;
- akkaunt o'chirilganda hisoblagich umuman o'qilmaydi (`deleted_at is not
  null`), demak o'chirilgan akkauntning tokeni ham o'lik;
- akkaunt bloklanganda ham xuddi shunday (`banned_at is not null`) — ban
  o'sha zahoti kuchga kiradi, tokenning muddati kutilmaydi va soket ham
  ochilmaydi;
- tekshiruv `JwtService.userIdFrom` ichida — REST filtri ham, WebSocket
  handshake'i ham shu yerdan o'tadi, ya'ni bekor qilingan token soket ocha
  olmaydi.

Muddati o'tgan yoki buzilgan token avvalgidek `401`. Hisoblagich xotirada emas,
`users` jadvalida: server qayta ishga tushganda unutiladigan bekor qilish —
bekor qilish emas.

**V6 dan oldin chiqarilgan tokenlarda `gen` yo'q va ular rad etiladi** — shu
migratsiyadan keyin hamma bir marta qaytadan kiradi.

### Qurilma tokeni

Har bir muvaffaqiyatli kirish javobida `deviceToken` ham bor (`DeviceTokens`,
OWASP'ning «device cookie» usuli). Ilova uni akkauntdan chiqqandan keyin ham
saqlaydi va o'sha akkauntga keyingi `/auth/login` da yuboradi: shunda xato
parollar shu telefonning o'z hisobida sanaladi va begona odamning urinishlari
egasini to'smaydi.

- U hech narsani ochmaydi: parol baribir so'raladi. JWT emas, `JWT_SECRET` dan
  alohida hosil qilingan kalit bilan imzolanadi — birini ikkinchisining o'rniga
  ishlatib bo'lmaydi.
- Ichida akkaunt, `token_generation`, tasodifiy qurilma raqami va berilgan vaqt
  bor; 180 kun yashaydi. Parol almashganda, tiklanganda, akkaunt bloklanganda va
  chiqilganda (barcha sessiyalar bilan birga) o'ladi. Chiqayotgan telefon o'zinikini
  `/auth/logout` ga yuborsa, o'sha raqam bilan yangisini oladi; boshqa telefonlarniki
  o'ladi va ular keyingi kirishgacha umumiy hisobda bo'ladi.
- Yaroqsizi indamay e'tiborga olinmaydi: javob tokensiz kirishdagidek. Eski
  ilovalar uni yubormaydi va avvalgidek ishlaydi.
- Serverda saqlanmaydi va jurnalga yozilmaydi.

---

## REST API

Barchasi `/api` ostida. `*` — token talab qilinmaydi.

### Auth
| Method | Path | Izoh |
|---|---|---|
| POST\* | `/auth/google` | `{idToken, acceptedTerms}` → `{token, user, needsNickname, deviceToken}`. `acceptedTerms` faqat akkaunt yangi bo'lsa kerak: usiz `400 terms_required`, o'sha `idToken` ni rozilik bilan qayta yuborsa bo'ladi |
| POST\* | `/auth/register` | `{nickname, email, password, acceptedTerms}` — akkaunt yaratadi, email kodi yuborilsa `recoveryEmailSent: true` qaytaradi; roziliksiz `400 terms_required` |
| POST\* | `/auth/login` | `{nickname, password, deviceToken?}` — parol bilan token oladi; javobi Google'dagidek |
| POST | `/auth/recovery-email/request` | `{email, currentPassword}` → `{sent}` — joriy foydalanuvchiga email tasdiqlash kodi; bearer token kerak. Parolsiz `400 password_required`, noto'g'risi bilan `400 wrong_password` (o'z cheklovi bor, kirish cheklovida ham sanaladi) |
| POST | `/auth/recovery-email/verify` | `{code}` — pending emailni tasdiqlaydi; bearer token kerak |
| GET | `/auth/recovery-email/status` | tasdiqlangan/kutilayotgan email holati va kodni qayta yuborishgacha qolgan soniya; bearer token kerak |
| POST\* | `/auth/password-reset/request` | `{email}` → `{deliveryAvailable}` — faqat SMTP xizmati umumiy sozlanganini bildiradi; email akkauntga bog'langanini oshkor qilmaydi |
| POST\* | `/auth/password-reset/complete` | `{email, code, newPassword, rememberDevice?}` — parolni almashtiradi va eski sessiyalarni tugatadi: `204`, `rememberDevice: true` bo'lsa `200 {userId, nickname, deviceToken}` |
| POST\* | `/auth/dev` | `{displayName}` — faqat `DEV_LOGIN_ENABLED=true` |
| POST\* | `/auth/logout` | `{deviceToken?}` — akkauntning barcha tokenlarini bekor qiladi: `204`, o'z qurilma tokenini yuborganga `200 {deviceToken}`. Tokensiz chaqirilsa hech nima qilmaydi, `204` |

### Foydalanuvchi
| Method | Path | Izoh |
|---|---|---|
| GET | `/users/me` | joriy profil (qisqa shakl) |
| GET | `/users/nickname/check?value=` | `{available, reason, suggestions[]}` — onboarding maydoni uchun |
| PUT | `/users/me/nickname` | `{nickname}` → band bo'lsa `409 nickname_taken`, qoidaga to'g'ri kelmasa yoki odobsiz bo'lsa `400 nickname_invalid`, administrator almashtirgan bo'lsa 30 kun davomida `403 nickname_locked` |
| PUT | `/users/me/password` | `{currentPassword, newPassword}` → `{token, user, needsNickname, deviceToken}`, xuddi kirishdagidek. Boshqa barcha sessiya va soketlar tugaydi. Rad javoblari: `400 no_password` (Google akkaunti), `password_required`, `wrong_password` va yangi parol qoidalari |
| PUT | `/users/me/city` | `{city}` — ko'rinmas belgilar olib tashlanadi, odobsiz bo'lsa `400 city_offensive` |
| GET | `/users/me/profile` | statistika, 30 kunlik reyting grafigi, 8 ta nishon |
| GET | `/users/{id}/profile` | boshqa o'yinchi profili |
| GET | `/users/search?q=` | taxallus bo'yicha qidiruv (blok bor o'yinchilar ko'rinmaydi) |
| DELETE | `/users/me` | akkauntni o'chirish — `204`, token shu zahoti o'lik. Baza band bo'lib, qayta urinishlar ham o'tmasa — `503 try_again`, akkaunt butunligicha qoladi (do'stlik so'rovlarida ham shu kod) |
| POST | `/users/{id}/block` | bloklash — `204`; do'stlik va kutayotgan do'stlik so'rovlari (ikkala tomonga) o'chadi; qayta bloklash hech narsani o'zgartirmaydi; o'zini — `400 self_block` |
| DELETE | `/users/{id}/block` | blokni olish — `204` (tugagan do'stlik qaytmaydi) |
| GET | `/users/me/blocks` | o'zi bloklaganlar: `[{user, blockedAt}]`, eng yangisi birinchi |
| POST | `/users/{id}/report` | `{reason, details?, context?, matchRef?}` → `201 {id}`. `reason`: `SPAM`, `ABUSE`, `CHEATING`, `INAPPROPRIATE_NAME`, `OTHER`; `context`: `chat`, `duel`, `profile`; `details` ko'pi bilan 500, `matchRef` 64 belgi. Bir o'yinchidan sutkada 10 tadan ortig'i — `429 report_limit`; o'zi haqida — `400 self_report` |

**`displayName`** (Google'dagi ism) boshqa o'yinchilarga faqat taxallus
tanlanmaguncha yuboriladi; keyin uni egasi (`/users/me`, `hello`) va admin panel
ko'radi. Google ism bermasa, neytral `player` yoziladi, emaildan olinmaydi.

**Bloklash nima qiladi.** Blokni kim qo'ygan bo'lishidan qat'i nazar, u ikki
tomonga ham ta'sir qiladi: jangdagi chat va reaksiyalar ular o'rtasida
yetkazilmaydi (1v1 da ham, 2v2 da ham — 2v2 da qolgan ikki kishi eshitaveradi),
bir-birini jangga chaqira olmaydi, jamoaga taklif qila olmaydi va do'stlik
so'rovi yubora olmaydi (`blocked`), navbat ularni juftlamaydi (2v2 navbati ham
— jamoalar orasida blok bo'lsa), qidiruvda bir-birini ko'rmaydi, mavjud
do'stlik esa bekor bo'ladi. Rad javobi kim bloklaganini aytmaydi, chat esa
jim tashlab yuboriladi — xato qaytarsa, bloklangan o'yinchiga bloklanganini
aytib qo'yardi. Allaqachon boshlangan jang davom etadi, faqat jim.

### Do'stlar
| Method | Path | Izoh |
|---|---|---|
| GET | `/friends` | onlayn/oflayn holati bilan |
| GET | `/friends/requests` | kelgan takliflar (+ umumiy do'stlar soni) |
| GET | `/friends/requests/count` | pastki paneldagi nishoncha uchun |
| POST | `/friends/requests` | `{userId}` — qarama-qarshi so'rov bo'lsa avtomatik qabul qilinadi |
| POST | `/friends/requests/{id}/accept` · `/decline` | |
| DELETE | `/friends/{userId}` | do'stlikni bekor qilish |

### Janglar
| Method | Path | Izoh |
|---|---|---|
| GET | `/matches?limit=` | tugagan janglar ro'yxati (raqib, natija, delta, sabab) |
| GET | `/matches/{id}` | bitta jangning to'liq zanjiri |

### Reyting va mashq
| Method | Path | Izoh |
|---|---|---|
| GET | `/leaderboard/global?limit=` | `{rows[], me}` — pastdagi "sizning o'rningiz" qatori bilan |
| GET | `/leaderboard/friends` | o'zi va do'stlari orasida |
| GET | `/practice/word` | kunlik so'z: `{word, ipa, meaning}` |
| GET | `/practice/hints?letter=&limit=` | "?" tugmasi uchun maslahatlar |
| GET | `/themes` | mavzuli bot jangi uchun `[{id, name}]` — server build'i bilan birga o'zgaradi, shuning uchun soket emas, REST |

### Turnirlar

Pulsiz, admin tomonidan boshqariladigan yagona eliminatsiya turnirlari — o'z
ro'yxatdan o'tish yo'q, hech qanday to'lov yo'q. Ochiq (`PUBLIC`) va Global
turnirning bracketi tizimga kirgan har kimga ko'rinadi — tomosha qilish uchun
qatnashchi bo'lish shart emas.

**Yopiq turnir** (`PRIVATE`, do'stlarniki ham, adminniki ham) faqat o'z
odamlariniki: tashkilotchisi, unda joyi borlar (2v2 da jamoaning ikkalasi),
taklifga hali javob bermaganlar va adminlar. Taklifni rad etgan yoki ro'yxatdan
chiqarilgan o'yinchi uni boshqa ko'rmaydi — qayta taklif qilinsa, yana ko'radi.
Qolganlar uchun u yo'q: ro'yxatlarda chiqmaydi, har bir yo'l esa mavjud bo'lmagan
id bilan aynan bir xil javob beradi (`404 tournament_not_found`,
`/accept` va `/decline` da `404 invite_not_found`; soketda begona jang id'siga
`match_not_found`). Id'lar ketma-ket berilgani uchun har qanday farq ularni sanab
chiqishga yo'l ochardi — so'rovlar soni ham bir xil
(`TournamentService#requireVisible`).

| Method | Path | Izoh |
|---|---|---|
| GET | `/tournaments/active` | hozir o'ynalayotgan, shu o'yinchi ko'ra oladigan turnirlar — lobbi kartochkasi uchun |
| GET | `/tournaments/{id}` | to'liq bracket: barcha bosqichlar, har bir jangning holati va g'olibi. Yopiq turnirniki — faqat o'z odamlariga |
| GET | `/tournaments/mine` | javobsiz takliflar va boshlashga tayyor janglar — jonli soket kadrining REST zaxira nusxasi |
| POST | `/tournaments/{id}/accept` · `/decline` | faqat shu taklifning egasi uchun. Hamma joy band bo'lsa qabul qilish `409 tournament_full`, turnir boshlangan bo'lsa `400 tournament_not_open` qaytaradi |
| POST | `/tournaments/{id}/cancel` | faqat tashkilotchi uchun — o'zi tashkil qilgan turnirni bekor qiladi |
| POST | `/tournaments/{id}/remove` | `{userId}` — faqat tashkilotchi uchun va faqat boshlanishidan oldin: taklif qilingan yoki qabul qilgan o'yinchining joyini bo'shatadi (2v2 da butun jamoaniki, `userId` ikkalasidan biri). Joyga yana istalgan o'yinchini, o'shaning o'zini ham, taklif qilsa bo'ladi. Ro'yxatda yo'q bo'lsa `404 participant_not_found`, boshlangan bo'lsa `400 tournament_not_open` |

Jang o'ynalayotganda server to'xtasa, uning natijasi yo'q: jang faqat xotirada
edi. Keyingi startda bunday janglar yana "tayyor" holatiga qaytadi va ikkala
tomonga qayta taklif qilinadi (`InterruptedMatchRecovery`) — boshidan
o'ynaladi, yangi muddat bilan. Bu serverning **bitta nusxasiga** mo'ljallangan: ikkitasi bitta
bazada yonma-yon ishlasa, yangisi eskisining jonli jangini ham qaytarib yuborardi.

**Kelmagan o'yinchi.** Jang faqat hamma (2 yoki 4 kishi) onlayn va bo'sh bo'lsa
boshlanadi. Aks holda "Boshlash"ni bosgan o'yinchiga kim yo'qligi va jang
qachongacha kutishi aytiladi (`opponent_offline`), kelgani esa jang qatoriga
yoziladi. Cho'ntakdagi uxlagan telefon onlayn emas: 65 soniya jim turgan ulanish
ham, `ping` ida 10 soniyadan beri orqa fonda ekanini aytayotgan ilova ham
(`wordbattle.presence`). Har bir jangning muddati bor (`ready_deadline`: 24 soat, Global
turnirda 45 daqiqa). U o'tgach `TournamentSweep` (har 30 soniyada, startdan 15
soniya keyin ham) jangni o'yinsiz hal qiladi: ko'proq a'zosi kelgan tomon keyingi
bosqichga chiqadi; teng bo'lsa — reytingi yuqorisi (2v2 da yig'indisi), so'ng
seed'i oldingisi. Reyting, statistika, streak va tarix o'zgarmaydi, jang
`walkover` deb belgilanadi. Kimdir shu paytda boshqa jangda bo'lsa — tugashi
kutiladi. Akkaunti o'chirilgan yoki bloklangan o'yinchi kutilmaydi: ochiq
turnirda joyi bo'shaydi, boshlanganida raqibi darhol o'tadi. Ikkala tomon ham
yo'q bo'lsa ham bracket oxirigacha boradi — finalda hech kim qolmasa, turnir
g'olibsiz tugaydi. Hali boshlanmagan do'stlar turnirini esa faqat tashkilotchisi
boshlay oladi: uning akkaunti o'chirilsa yoki bloklansa, turnir bekor qilinadi
(`tournament.cancelled`), boshlangani davom etadi. Ochiq (`PUBLIC`) yakkalik
turniri bundan mustasno: oxirgi bo'sh joyni olgan o'yinchi uni o'zi boshlaydi.
Ammo joylari takliflar bilan to'lib bo'lgan bo'lsa, u ham bekor qilinadi.

Har bir turnir tashqariga `https://<WB_LINK_HOST>/t/<id>` ko'rinishidagi
havola sifatida ulashilishi mumkin (native share sheet, `organize_tournament_manage_screen.dart`
va `tournament_bracket_screen.dart`dagi ulashish tugmasi). Android'da bu havola
App Links orqali ilovani to'g'ridan-to'g'ri o'sha turnirning bracketiga ochadi.
Yopiq turnirning havolasi faqat taklif qilinganlarga ish beradi: ulashish matni
shuni aytadi, taklif qilinmagan o'yinchiga esa ilova turnir yopiq yoki endi yo'q
ekanini va tashkilotchidan taklif so'rash kerakligini tushuntiradi.
Buning uchun uch joy bir xil domenni aytishi kerak: ilovaning
`--dart-define=WB_LINK_HOST`, Android manifestini quradigan `wbLinkHost` Gradle
xossasi, va shu domenda turgan bu server — u `GET /.well-known/assetlinks.json`
ni `ASSETLINKS_SHA256` dan yig'ib beradi (token so'ralmaydi). Barmoq iz release
keystore'dan olinadi (`keytool -list -v -keystore <keystore yo'li> | grep
SHA256`), Play App Signing yoqilgan bo'lsa esa Play Console → Setup → App
signing dagi "App signing key certificate" dan — keystore'ning o'zi qanday
yaratilishi uchun ildiz papkadagi
[`README.md`](../README.md#release-imzosi)dagi "Release imzosi" bo'limiga,
to'liq ro'yxat uchun "Domen olinganda" bo'limiga qarang. `ASSETLINKS_SHA256`
bo'sh bo'lsa fayl bo'sh ro'yxat qaytaradi va Android havolani brauzerda ochadi.
iOS'da esa hozircha Universal Links yo'q (Apple Developer akkaunti yo'q),
shuning uchun havola oddiy brauzerda ochiladi.

Havola brauzerda ochilsa, `GET /t/{id}` (`TournamentLinkController`) oddiy sahifa
beradi: bu Word Battle turniri, uni ilovada oching yoki ilovani o'rnating.
Turnir nomi faqat ochiq (`PUBLIC`) turnirda ko'rinadi; yopiq, Global va
umuman yo'q turnirning sahifasi bir xil, qatnashchilar esa hech qachon
ko'rsatilmaydi. "Ilovada ochish" tugmasi faqat Android'da chiqadi va so'rov
kelgan domenni ishlatadi, shuning uchun reverse proxy asl domenni uzatishi kerak
(nginx'da `proxy_set_header Host $host;`).

### Admin panel

Hammasi `/admin` ostida va faqat `users.is_admin = true` bo'lgan akkaunt uchun.
Boshqa har qanday token — `403 forbidden`, tokensiz — `401`. Birinchi admin
faqat `ADMIN_BOOTSTRAP_USER_ID` orqali paydo bo'ladi (yuqoridagi jadval).
Adminning o'ziga ham sessiyadan tashqari `X-Admin-Pass` kerak, usiz —
`403 second_factor_required`: [Ikki bosqichli kirish](#ikki-bosqichli-kirish).

`ADMIN_LOCAL_ONLY=true` panelni server turgan mashinaning o'zida qoldiradi:
boshqasiga, admin bo'lsa ham, `403 admin_local_only`. So'rov ichkaridan deb
hisoblanishi uchun uchalasi birga kerak (`LocalRequests`): ulanish loopback'dan;
so'rovda hech qanday proxy izi yo'q (`X-Forwarded-*`, `Forwarded`, `Via`, `CF-*`,
`CDN-Loop` va boshqalar); `Host` — `localhost` yoki loopback manzili. Har bir belgi
faqat rad etishga ishlaydi: chaqiruvchi sarlavha qo'shib faqat o'ziga yomon
qiladi, Cloudflare o'zi qo'shganini esa olib tashlay olmaydi. Istisno: so'rovni
emas, baytlarni o'tkazadigan tunnel (`ssh -R`) iz qoldirmaydi — uni bu portga
ulamang (`ssh -L` ham shunday, lekin uni faqat serverga kira oladigan odam
ochadi). `deploy/` dagi o'rnatishda yoqmang: u yerda hamma narsa Caddy orqali keladi.

| Method | Path | Izoh |
|---|---|---|
| GET | `/admin/second-factor` | `{ready, here, recoveryCodesLeft}` — ilova ulanganmi, shu yerdan ulasa bo'ladimi. Shu va keyingi uchtasi `X-Admin-Pass` siz ishlaydi |
| POST | `/admin/second-factor/pass` | `{code}` (ilovadagi yoki zaxira kod) → `{pass, expiresAt}`. Rad javoblari: `400 wrong_code`, `code_used`, `409 second_factor_not_set_up`, `second_factor_unreadable`, `429 too_many_attempts` |
| POST | `/admin/second-factor/set-up` | `{code?}` → `{secret, link}`, bir marta ko'rsatiladi. Faqat serverning o'zidan (`403 second_factor_local_only`); ulangan ilova bo'lsa, uning kodi yoki zaxira kod shart (`400 second_factor_code_required`) |
| POST | `/admin/second-factor/confirm` | `{code}` — yangi ilovaning birinchi kodi → `{pass, expiresAt, recoveryCodes[]}`. Faqat serverning o'zidan, `set-up` dan keyin 15 daqiqa ichida (`409 second_factor_no_set_up`) |
| POST | `/admin/second-factor/recovery-codes` | `{code}` (faqat ilovadagi) → `{recoveryCodes[]}`, eskilari o'chadi |
| GET | `/admin/users?q=&page=&size=` | taxallus, ism yoki id bo'yicha qidiruv; o'chirilgan va bloklangan akkauntlar ham ko'rinadi |
| GET | `/admin/users/{id}` | profil, statistika, ban holati; xat egasini tekshirish uchun `recoveryEmail` (faqat tasdiqlangani, aks holda `null`), `googleSignIn`, `passwordSignIn`. Bu uchtasi ro'yxatlarda yo'q |
| DELETE | `/admin/users/{id}` | `{reason}` (majburiy, 255 belgigacha) → `204`. O'yinchining o'zi o'chirgani bilan bir xil ish: jang yutqaziladi, soket yopiladi, tokenlar o'ladi, ma'lumotlar o'chadi. Qaytarib bo'lmaydi. Rad javoblari: `404 user_not_found`, `409 already_deleted`, `400 cannot_delete_self`, `cannot_delete_admin`, `bot_account`, `reason_names_account` (sababda taxallus, ism yoki email bor). Auditga `user_delete` yoziladi. Tartibi: [`docs/play/account-deletion.md`](../docs/play/account-deletion.md) |
| POST | `/admin/users/{id}/ban` | `{reason}` (ixtiyoriy) — jangdan va soketdan chiqaradi, barcha tokenlarini o'ldiradi |
| POST | `/admin/users/{id}/unban` | |
| PUT | `/admin/users/{id}/nickname` | `{nickname}` — onboarding bilan bir xil qoidalar. O'yinchi uni 30 kun almashtira olmaydi (`users.nickname_locked_until`) |
| GET | `/admin/matches?page=&size=` | barcha janglar (hech kimga bog'lanmagan) |
| GET | `/admin/metrics` | foydalanuvchilar, banlanganlar, bugungi janglar, bot/inson |
| GET | `/admin/audit-log?page=&size=` | har bir o'zgarish — kim, kimga, qachon |
| GET | `/admin/reports?status=&page=&size=` | o'yinchilar shikoyatlari, eng yangisi birinchi, ikkala tomon nomi bilan. `status`: `open` (standart) yoki `resolved` |
| POST | `/admin/reports/{id}/resolve` | shikoyatni yopadi — audit jurnaliga `report_resolve` yoziladi; yopilganini qayta yopish hech narsa yozmaydi |
| GET | `/admin/pace` | javoblari dasturnikiga o'xshagan o'yinchilar, raqamlari va janglari bilan — [yuqoriga qarang](#dasturga-oynatayotganlar). `{limits, players: [{userId, nickname, rating, banned, judgedDuels, duels[]}]}`, ko'pi bilan 100 ta |
| POST | `/admin/pace/{userId}/review` | ko'rib chiqildi — `204`; o'yinchi ro'yxatdan chiqadi va faqat keyingi janglari uchun qaytadi. Auditga `pace_review` yoziladi, ro'yxatda yo'q o'yinchi uchun hech narsa |
| POST | `/admin/tournaments` | `{name, size}` — `size` 4/8/16/32 bo'lishi shart |
| GET | `/admin/tournaments?page=&size=` | barcha turnirlar |
| GET | `/admin/tournaments/{id}` | qatnashchilar ro'yxati + (boshlangan bo'lsa) bracket |
| POST | `/admin/tournaments/{id}/invite` | `{userId}` — `/users/search` orqali topilgan o'yinchini taklif qiladi |
| POST | `/admin/tournaments/{id}/start` | qabul qilganlar soni `size` ga teng bo'lgandagina ishlaydi; reyting bo'yicha seed qiladi va 1-bosqichni boshlaydi |
| POST | `/admin/tournaments/{id}/remove` | `{userId}` — `/tournaments/{id}/remove` ning o'zi, istalgan turnirda; auditga `tournament_remove` yoziladi. Global turnirda bo'shagan joyga reyting bo'yicha keyingi o'yinchi taklif qilinadi |
| POST | `/admin/tournaments/{id}/cancel` | istalgan turnirni bekor qiladi (tugagan yoki allaqachon bekor qilinganidan tashqari) |

Har bir o'zgartirish `admin_audit_log` ga o'zgarishning **o'zi bilan bitta
tranzaksiyada** yoziladi. Hech narsa o'zgarmagan bo'lsa (masalan, allaqachon
bloklangan akkauntni qayta bloklash) yozuv ham qo'shilmaydi.

#### Ikki bosqichli kirish

Parol, Google akkaunti yoki telefondagi sessiya o'g'irlansa, panel ochilmasin:
u kirgandan keyin telefondagi ilovaning (Google Authenticator va shunga
o'xshashlar) 6 xonali kodini ham so'raydi. O'yinga kirishga bu ta'sir qilmaydi.

**Birinchi marta ulash.** Server ishlab turgan mashinaning o'zida:

1. Panelni `http://localhost:8080` ga ulab oching va odatdagidek kiring:

   ```bash
   flutter run -d chrome --web-port 5000 -t lib/main_admin.dart --dart-define=WB_API=http://localhost:8080
   ```

   Server `CORS_ALLOWED_ORIGINS=http://localhost:5000` bilan ishlayotgan bo'lsin.
   Linux'da `-d linux` ham bo'ladi, unga CORS kerak emas (faqat parol bilan kiriladi).
2. Ilovada «+» → «Enter a setup key» ni bosing va panel ko'rsatgan kalitni kiriting.
3. Ilova ko'rsatgan kodni panelga yozing.
4. 8 ta zaxira kodni qog'ozga yozing yoki parol menejeriga saqlang. Ular boshqa
   ko'rsatilmaydi.

Keyin panel istalgan joydan ochiladi va faqat kodni so'raydi.

**Server uzoqda bo'lsa**, kompyuteringizda `ssh -L 8080:localhost:8080 SERVER` ni
ishlatib turing va yuqoridagi qadamlarni o'z kompyuteringizda bajaring: server bu
so'rovlarni o'zinikidek ko'radi. Server Docker ichida bo'lsa, bu yetmaydi, chunki
konteyner uchun hostning o'zi ham begona. Unda serverda, compose fayli turgan papkada
(`docker-compose.yml` da xizmat nomi `app` emas, `api`):

```bash
docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "$(docker compose ps -q app)"
docker compose exec app nc -lk -p 8081 -e nc 127.0.0.1 8080    # tugagach Ctrl+C
```

va kompyuteringizda chiqqan manzillardan biri bilan: `ssh -L 8080:MANZIL:8081 SERVER`.

**Kundalik ish.** Kod panelni 12 soatga ochadi, bir soat ishlatilmasa — undan oldin
yopadi (server qayta ishga tushganda ham bir soatdan oldin berilganlari o'ladi). Kod
yana so'ralganda ochiq turgan sahifa joyida qoladi. Panelning «Ikki bosqichli kirish»
bo'limida zaxira kodlarni yangilash va ilovani boshqa telefonga almashtirish mumkin
(almashtirish ham faqat serverning o'zida).

**Telefon yo'qolsa**, «Zaxira kod bilan» kiring va o'sha bo'limda ilovani almashtiring.

##### Hammasi yo'qolsa

Zaxira kodlar ham yo'q bo'lsa, serverning o'ziga kirish kerak:

1. Serverni `ADMIN_SECOND_FACTOR_RESET_USER_ID=<users.id>` bilan qayta ishga
   tushiring. Jurnalda «ikki bosqichli kirish va zaxira kodlar o'chirildi» chiqadi.
2. Ilovani qaytadan ulang (yuqoridagi qadamlar) va o'zgaruvchini olib tashlang.

O'zgaruvchi bitta akkaunt uchun **bir marta** ishlaydi: qolib ketsa ham, keyin ulangan
ilovaga tegmaydi (jurnalga shunday deb yozadi). Shu akkauntga yana kerak bo'lsa,
serverni avval bir marta usiz ishga tushiring.

##### Qanday ishlaydi

- Kod — RFC 6238 (HMAC-SHA1, 30 soniya, 6 raqam). Soat farqi uchun oldingi va keyingi
  kod ham o'tadi. Bitta kod bir marta: oxirgi ishlatilgani bazada, qayta ishga
  tushirish uni yana yaroqli qilmaydi.
- Xato kod bitta akkauntga birdaniga 5 ta, so'ng har 10 daqiqada bittadan. Har beshinchi
  xatosi auditga yoziladi. Hisob xotirada, o'yinga kirish cheklovidan alohida.
- `X-Admin-Pass` ni server o'zining alohida kaliti bilan imzolaydi; u sessiya ham, qurilma
  tokeni ham emas va ularning o'rniga o'tmaydi. Akkauntga, `token_generation` ga va
  ulangan ilovaga bog'langan: parol almashsa, chiqilsa, akkaunt bloklansa, admin roli
  olinsa yoki ilova almashsa — o'ladi.
- Kalit bazada AES-GCM bilan shifrlangan, shifr kaliti `JWT_SECRET` dan hosil qilinadi.
  Zaxira kodlarning faqat SHA-256 xeshi saqlanadi. Birortasi jurnalga ham, auditga ham
  yozilmaydi. Akkaunt o'chsa, hammasi u bilan o'chadi.
- **`JWT_SECRET` almashsa**, ilovadagi kodlarni tekshirib bo'lmay qoladi
  (`second_factor_unreadable`). Zaxira kodlar ishlayveradi: bittasi bilan kiring va
  serverning o'zida ilovani boshqa zaxira kod bilan almashtiring. Zaxira kod bo'lmasa —
  [yuqoridagi yo'l](#hammasi-yoqolsa).
- Auditda: `second_factor_set_up`, `second_factor_codes_renewed`,
  `second_factor_recovery_used`, `second_factor_wrong_codes`, `second_factor_removed`.

Xatolar bir xil shaklda: `{"code": "...", "message": "...", "timestamp": "..."}`.

### `/api` dan tashqari (token kerak emas)

| Method | Path | Izoh |
|---|---|---|
| GET | `/privacy` | Maxfiylik siyosati — o'zbekcha HTML sahifa, pastida inglizcha qisqacha mazmuni. Aloqa manzili va operator nomi `LEGAL_CONTACT_EMAIL` / `LEGAL_OPERATOR_NAME` dan qo'yiladi (HTML-escape qilingan) |
| GET | `/terms` | Foydalanish shartlari — xuddi shunday |
| GET | `/delete-account` | Akkauntni ilovasiz o'chirish yo'li, nimalar o'chishi va nimalar qolishi — Google Play shu havolani so'raydi. Sahifaning o'zi hech narsani o'chirmaydi |
| GET | `/t/{id}` | ulashilgan turnir havolasi ilovasiz ochilganda ko'rinadigan sahifa — [Turnirlar](#turnirlar)ga qarang. Har doim `200`; hech qanday skript yo'q va sahifa uni taqiqlaydi (`Content-Security-Policy`) |
| GET | `/.well-known/assetlinks.json` | Android App Links bayonoti, `ASSETLINKS_SHA256` dan; bo'sh bo'lsa `[]` |

Ikkala sahifa matni `src/main/resources/legal/` da. Bu **shablon** — ilova
haqiqatda to'playdigan ma'lumotlar asosida yozilgan, lekin do'konga
chiqarishdan oldin uni yurist ko'rib chiqishi kerak (ildiz
[`README.md`](../README.md#maxfiylik-siyosati-va-shartlar) ga qarang).

---

## WebSocket protokoli

Ulanish: `ws://host/ws?token=<jwt>`. Har bir kadr —
`{"type": "...", "payload": {...}}`.

### Mijoz → server

| type | payload | Nima qiladi |
|---|---|---|
| `queue.join` | — | raqib qidirishni boshlaydi |
| `queue.leave` | — | qidiruvni bekor qiladi |
| `queue.bot` | `{rating, theme?}` | qidiruvsiz bot jangi: reyting 200–2000 ga qisiladi, `theme` — `GET /api/themes` dagi id (bo'lmasa to'liq lug'at, notanish id — `unknown_theme` xatosi) |
| `duel.submit` | `{word}` | so'z yuboradi |
| `duel.forfeit` | — | jangdan chiqadi (mag'lubiyat) |
| `duel.power_up` | `{type}` | kuchaytirgichni sarflaydi: `add_time` (+10 s), `skip_letter`, `hint`, `pressure`. Faqat bot bilan mashqda va faqat o'z navbatida; har biri jangda bir marta. Rad javoblari: `not_a_bot_duel`, `not_your_turn`, `power_up_spent`, `unknown_power_up` |
| `duel.chat` | `{text}` | raqibga matn yuboradi (jang davomida, saqlanmaydi; o'rtada blok bo'lsa jim tashlab yuboriladi; odobsiz so'z bo'lsa hech kimga bormaydi — `message_offensive` xatosi) |
| `duel.reaction` | `{emoji}` | tayyor emoji ro'yxatidan biri: 🔥😂👏😮🤝😢 |
| `invite.send` | `{userId}` | do'stni jangga chaqiradi (oldingisi javobsiz tursa `invite_pending`, hozirgina rad etilgan bo'lsa `invite_refused`; o'rtada blok bo'lsa — `blocked` xatosi; `team_invite.send` ham xuddi shunday) |
| `invite.accept` / `invite.decline` | `{inviteId}` | chaqiruvga javob |
| `tournament.accept` / `tournament.decline` | `{tournamentId}` | turnir taklifiga javob |
| `tournament.match_start` | `{tournamentMatchId}` | tayyor turnir jangini boshlaydi — ikkala tomondan biri bossa yetarli, lekin hamma onlayn va bo'sh bo'lishi kerak: aks holda `opponent_offline` yoki `duel_unavailable` xatosi, bosgan o'yinchining kelgani esa yoziladi |
| `team_invite.send` | `{userId}` | do'stni jamoa tuzishga chaqiradi (2v2) |
| `team_invite.accept` / `team_invite.decline` | `{inviteId}` | jamoa taklifiga javob |
| `team.cancel` | — | tuzilgan (hali navbatga qo'yilmagan yoki qo'yilgan) jamoani tarqatadi |
| `team.queue.join` / `team.queue.leave` | — | jamoa nomidan raqib jamoa qidirishni boshlaydi/bekor qiladi — ikkala a'zodan biri yuborsa kifoya |
| `team_duel.submit` | `{word}` | 2v2 jangida so'z yuboradi |
| `team_duel.forfeit` | — | 2v2 jangdan chiqadi (jamoasi mag'lub bo'ladi) |
| `team_duel.chat` | `{text}` | qolgan uch ishtirokchiga matn yuboradi (jang davomida, saqlanmaydi; odobsiz so'z — `duel.chat` dagidek) |
| `team_duel.reaction` | `{emoji}` | `duel.reaction` bilan bir xil emoji ro'yxati, qolgan uch ishtirokchiga |
| `ping` | `{away?}` | `pong` qaytadi. `away: true` — ilova hozir ekranda emas (orqa fonda yoki ekran o'chiq); bo'lmasa — ekranda. Faqat turnir jangini boshlashda hisobga olinadi |

### Server → mijoz

| type | Muhim maydonlar |
|---|---|
| `hello` | `user`, `rules{turnSeconds,minWordLength,wordsToWin,inviteTimeoutSeconds,ratedDuelsPerPairPerDay}`, `onlineCount`, `pendingFriendRequests`, `state{duelId,teamDuelId,team,queue,missedResult}` — har doim birinchi kadr, pastga qarang |
| `session.replaced` | `message` — hisob boshqa qurilmada ochildi; shundan keyin server bu soketni `4001` kodi bilan yopadi |
| `queue.joined` / `queue.left` | — |
| `match.found` | `duelId, opponent, rated, theme?, yourTurn, seedWord, needLetter, substitutedFrom?, turnSeconds, chain[]` |
| `duel.update` | `opponent, rated, theme?, chain[{word,mine,spentMs}], yourTurn, needLetter, substitutedFrom?, substitutionReason?, timeLeftMs, yourWords, opponentWords, opponentThinking` |
| `duel.rejected` | `code, message` — **navbat yo'qolmaydi**, faqat xato ko'rsatiladi |
| `duel.power_up` | `type, words[]` — kuchaytirgich sarflandi (tugma o'chadi); `words` faqat `hint` da to'la |
| `duel.finished` | `result(win/lose), reason, rated, delta, ratingBefore, ratingAfter, chainLength, yourWords, averageMs, newWords, streakDays, stuckLetter, hints[]` |
| `duel.chat` | `text` — raqibdan kelgan xabar |
| `duel.reaction` | `emoji` — raqibning reaksiyasi |
| `invite.sent` / `invite.incoming` / `invite.declined` / `invite.expired` | `inviteId`, `from`/`to`, `expiresInSeconds` |
| `duel.aborted` | `duelId, message` — server o'chmoqda, jang hech kimning foydasiga tugamadi |
| `tournament.invite` | `tournamentId, name, size, participantStatus` — ulanganda va qayta ulanganda, javobsiz taklif bo'lsa |
| `tournament.match_ready` | `tournamentMatchId, tournamentId, tournamentName, round, totalRounds, opponent, deadline` — ikkala joy ham to'lganda |
| `tournament.match_walkover` | `match, winnerUserId?, advanced, reason(no_show/rating/unavailable), message` — jang o'yinsiz hal bo'ldi; o'sha paytda oflayn bo'lgan o'yinchiga keyingi ulanishida |
| `tournament.removed` | `tournamentId, name, message` — hali boshlanmagan turnirdagi joy endi bu o'yinchiniki emas |
| `tournament.bracket_update` | `tournamentId` — bracket o'zgardi, ochiq bo'lsa mijoz `GET /tournaments/{id}` bilan qayta yuklaydi |
| `tournament.cancelled` | `tournamentId, name` — turnir bekor qilindi (tashkilotchi yoki admin tomonidan, yoki o'zi boshlana olmaydigan turnirning tashkilotchisi akkauntsiz qolgani uchun); barcha taklif qilinganlarga va, o'zi o'ynamasa ham, tashkilotchiga — har biriga bir marta |
| `team_invite.sent` / `team_invite.incoming` / `team_invite.declined` / `team_invite.expired` | `inviteId`, `from`/`to`, `expiresInSeconds` |
| `team.formed` | `teamId, partner` — ikkala a'zoga ham, taklif qabul qilinganda |
| `team.disbanded` | `teamId, reason` (`cancelled`/`disconnected`/`stale`) — jamoa tarqatilganda, boshqa a'zoga |
| `team.queue.joined` / `team.queue.left` | `since` / — — ikkala a'zoga ham; `left` a'zolardan biri boshqa jangga tushib yoki uzilib qidiruv tugaganda ham keladi |
| `team_duel.match_found` | `duelId, partner, opponentOne, opponentTwo, rated, yourTurn, turnPlayerId, seedWord, needLetter, substitutedFrom?, turnSeconds, chain[]` |
| `team_duel.update` | `rated, chain[{word,playerId,mine,ally,spentMs}], yourTurn, turnPlayerId, needLetter, substitutedFrom?, timeLeftMs, yourWords, partnerWords, opponentOneWords, opponentTwoWords` |
| `team_duel.rejected` | `code, message` — `duel.rejected` bilan bir xil kodlar |
| `team_duel.finished` | `result(win/lose), reason, rated, delta, ratingBefore, ratingAfter, chainLength, yourWords, averageMs, newWords, streakDays, stuckLetter, hints[], partner, opponentOne, opponentTwo` |
| `team_duel.chat` | `playerId, text` — to'rttadan qaysi biri yozgani `playerId` bilan aytiladi |
| `team_duel.reaction` | `playerId, emoji` — kim reaksiya qilgani `playerId` bilan aytiladi |
| `team_duel.aborted` | `duelId, message` — server o'chmoqda |
| `error` | `code, message` |

`duel.rejected` kodlari: `letters_only`, `too_long`, `too_short`,
`wrong_letter`, `already_used`, `not_a_word`, `off_theme` (faqat mavzuli
janglarda — so'z lug'atda bor, lekin mavzuga kirmaydi), `not_your_turn`.

**Ulangandan keyingi tartib.** `hello` doim birinchi. Undagi `state` server nimani
bilishini to'liq aytadi, bo'sh maydonlar ham `null` bo'lib keladi: ilova ekranida
qolib ketgan jang yoki jamoa shu bilan solishtiriladi (server qayta ishga
tushgandan keyin ular yo'q bo'ladi). So'ng, faqat bori: `tournament.invite`,
`tournament.match_walkover`, `tournament.match_ready`, 1v1 jangning holati
(`duel.update`) yoki o'tkazib yuborilgan natijasi (`duel.finished`), 2v2 niki
(`team_duel.update` yoki `team_duel.finished`). `missedResult: true` — jang
tugagan, natijasi hali yo'lda.

**Bir hisob, ikki qurilma.** Oxirgi ulangani qoladi. Oldingisi `session.replaced`
kadrini oladi va `4001` kodi bilan yopiladi — bu kodda qayta ulanish kerak emas,
aks holda ikki telefon bir-birini cheksiz uzib turardi. Shu ondan boshlab eski
soketdan kelgan kadrlar o'qilmaydi.

Uzilish = mag'lubiyat: soket yopilsa server jangni raqib foydasiga tugatadi
(aks holda simni sug'urish bepul qochish yo'li bo'lardi). Qayta ulanganda
server jangning joriy holatini o'zi yuboradi. Ulanishi ochiq turib, kelganini
o'qimay qo'ygan telefon ham uzilgan hisoblanadi: unga yozish 5 soniyadan oshsa,
server soketni yopadi (`PlayerSocket`) — aks holda qolgan o'yinchilar uni kutardi.

### 2v2 ("jamoa") rejimi

1v1 bilan bir qatorda, unga hech narsani o'zgartirmasdan qo'shilgan alohida
rejim: ikki juft do'st jamoa tuzadi (`team_invite.*`), navbatga qo'yiladi
(`team.queue.join` — buni ikkala a'zodan biri yuborsa kifoya, ikkalasi ham
navbatga tushadi), va ikkita jamoa topilganda 4 kishilik janga tushadi.

Navbat qat'iy aylanma tartibda: **A-jamoa 1-a'zosi → B-jamoa 1-a'zosi →
A-jamoa 2-a'zosi → B-jamoa 2-a'zosi**, so'ng yana boshidan. "1-a'zo" — taklifni
yuborgan, "2-a'zo" — uni qabul qilgan o'yinchi; qaysi jamoa "A" bo'lishi
o'zboshimchalik bilan — navbatga birinchi qo'yilgan jamoa. So'z zanjiri qoidasi
1v1 bilan aynan bir xil (kamdan-kam harflar, taymer, lug'at) — farqi shuki,
kimdir navbatini yutqazsa (vaqt tugashi, taslim bo'lish), butun jamoasi
mag'lub bo'ladi, faqat o'sha o'yinchi emas. O'yinchi bir vaqtda faqat bitta
jangda bo'ladi, qaysi rejimda bo'lmasin (`LiveDuels`).

Reyting: har bir o'yinchi alohida, Glicko-2 orqali, lekin **haqiqiy shaxs
emas, balki qarama-qarshi jamoaning ikkala a'zosining reytingi/og'ish
o'rtachasidan tuzilgan "virtual raqib"ga qarshi** hisoblanadi. 2v2 da botga
tushish yo'q; reytingsiz jang faqat bitta holatda bo'ladi — xuddi shu ikki jamoa
bir kunda uchtadan ko'p o'ynasa ([pastda](#qanday-ishlaydi)).
Jamoa tuzish va navbat xotirada saqlanadi (1v1dagi kabi); faqat yakuniy
natija (`team_matches`, `team_match_words`) bazaga yoziladi.

---

## Qanday ishlaydi

**Raqib qidirish.** Navbatdagi o'yinchi ±75 reyting oynasi bilan boshlaydi,
oyna har 3 soniyada 40 ga kengayadi va 33-soniyada maksimumga (±500) yetadi.
35 soniyada odam topilmasa — bot bilan jang boshlanadi. Bu ikki raqam bir-biriga
bog'liq: oyna maksimumga botdan oldin yetmasa, maksimum qog'ozda qolib ketadi —
avval shunday edi va reytingi 325 ball farq qiladigan ikki o'yinchi bir vaqtda
navbatda turib ham botga tushgan. Bot janglari reytingsiz, ya'ni bunday juftlik
o'zini ajratgan farqni yopa ham olmaydi.

**Bot janglari reytingsiz.** Ular kutish ekranida qotib qolmaslik uchun bor;
reyting bersa, ladderni bot ustidan yig'ish juda oson bo'lardi. Streak,
statistika va o'rganilgan so'zlar esa hisobga olinadi (`rated: false`).

**So'z tekshiruvi.** ~357 700 so'zli ro'yxat serverda (`words/valid-en.txt`),
bot esa ~7 350 keng tarqalgan so'zdan tanlaydi, shunda uning yurishlari tabiiy
ko'rinadi. Ikkala ro'yxat ham yuklanish paytida filtrlanadi — qisqartmalar
hammadan, atoqli otlar va odobsiz so'zlar esa bot pulidan olib tashlanadi
(`words/bot-excluded-en.txt`, `THIRD_PARTY.md`); o'yinchi ularni ayta oladi.

**Mavzuli janglar.** Bot bilan jangda o'yinchi mavzu tanlashi mumkin
(`GET /api/themes` → `queue.bot {"rating": N, "theme": "animals"}`). Shunda
butun jang shu mavzuning ro'yxati ichida o'ynaladi: o'yinchining so'zi ham
(`off_theme` rad javobi), botning yurishi ham. Mavzu qiyinlik o'rnini
egallamaydi — ro'yxat `common-en.txt` bo'yicha ikkiga bo'linadi, shuning
uchun kuchli bot o'sha mavzuning kamroq uchraydigan, uzunroq so'zlarini
o'ynaydi. Mavzu faqat shu yo'lda bor: odam bilan odam jangi va navbat
o'zgarmagan. Ro'yxatlar `words/theme-*-en.txt` — har biri 300–450 so'z va
har biri `valid-en.txt` ning ichki qismi.

**Nodir harflar.** Zanjir `x` yoki `z` ga tugasa, keyingi so'z oxirgi emas,
undan oldingi harf bilan boshlanadi (`wax` → `a`). Sabab ingliz tilining
o'zida: `x` ga mingga yaqin so'z tugaydi, bot pulida esa `x` bilan
boshlanadigani bittagina — `xerox`, u ham `x` ga tugaydi. Oddiy qoida bilan bu
ikki yurishlik tuzoq bo'lardi — arzon majburlanadi, chiqib bo'lmaydi, va odam
raqib ham xuddi shunday qotib qoladi. Harflar ro'yxati sozlanadi
(`wordbattle.duel.rare-letters`); almashtirish yuz berganda kadrda
`substitutedFrom` keladi va ilova duel ekranida bir qatorlik izoh chiqaradi.

Mavzuli jangda shu ro'yxatga o'sha mavzu javob bera olmaydigan harflar ham
qo'shiladi (odatda `y`, `q`, `u` — `DictionaryService.thinLetters`). Sabab bir
xil: 358 ming so'zli lug'at bitta yupqa harfni ko'taradi, uch yuz so'zli mavzu
esa ko'tarmaydi — `battery` dan keyin butun mavzuda bitta `y` so'zi qolsa, u
o'ynalgan zahoti zanjir tugab qoladi. Shuning uchun mavzudagi so'z
o'chirilmaydi, harf `x` bilan bir qatorda o'tkazib yuboriladi.

**Kuchaytirgichlar.** Faqat bot bilan mashqda, to'rttasi bor va har biri
jangda bir marta ishlatiladi (`duel.power_up`): `add_time` navbatga 10 soniya
qo'shadi (server taymerni ham qayta qo'yadi, ekrandagi raqam bilan cheklanib
qolmaydi), `skip_letter` joriy harfni rad etadi va zanjir undan oldingi harfga
o'tadi (nodir harf qoidasining o'zi, faqat o'yinchi bosgani —
`substitutionReason: "power_up"`), `hint` shu harfga mos uchta so'z ko'rsatadi
(mavzuli jangda mavzu ichidan), `pressure` esa botning **keyingi** javobini
1,2–2,4 s o'rniga 0,3–0,6 s ichida qaytaradi. Bot uchun "vaqt" shundan iborat:
uning soati yo'q, javobni darrov topadi va shunchaki kutib turadi — shuning
uchun bu kuchaytirgich botni jazolamaydi, o'yinchini tezroq raqibga o'rgatadi.
Reytingli jangda (odam bilan odam, 2v2, turnir) kuchaytirgich umuman yo'q:
server har qanday `duel.power_up` ni `not_a_bot_duel` bilan rad etadi. Hech
narsa bazaga yozilmaydi — zaryad jang bilan tug'iladi va jang bilan ketadi.

**Reyting.** Glicko-2 (rating / deviation / volatility), har jang — bitta
davr. Yangi o'yinchi tez, tajribalisi sekin harakatlanadi.

**Bir juftlikka kuniga uchta reytingli jang.** Kelishib yutqazib reyting
ko'tarishning oldini oladi (`RatedDuels`). To'rtinchisidan boshlab janglar oddiy
o'ynaladi: statistika, streak, so'zlar va tarix yoziladi, faqat reyting
o'zgarmaydi (`rated: false`). Bundan tashqari, chaqiruv orqali o'ynalgan
janglardan har bir o'yinchiga kuniga jami uchtasi reytingli — aks holda har bir
qo'shimcha akkaunt yana bir juftlik bo'lardi (`matches.invited`). 2v2 da navbat
topgan jamoada do'sti bor jang ham shu uchtaga kiradi
(`team_matches.among_friends`). O'yinchilar o'zlari tuzgan turnirlarda har bir
o'yinchiga kuniga jami to'rtta reytingli jang (`player_tournament`): 16 kishilik
bracketning hamma bosqichi. Admin va Global turnirlar bundan mustasno, bracket
esa reytingsiz jangdan keyin ham odatdagidek davom etadi. Kun — `TIME_ZONE`
bo'yicha, jang **boshlangan** paytdagi kun. Juftlik cheki uchun qanday topishgani
farqsiz: navbat, chaqiruv, turnir. 2v2 da xuddi shu ikki jamoa sanaladi. Qaror jang boshida olinadi va `match.found` /
`team_duel.match_found` da aytiladi, shuning uchun bir vaqtda tugagan janglar ham
chegaradan oshira olmaydi.

**Odobsiz so'zlar filtri.** Taxallus, shahar, turnir nomi va jang chati
`moderation/offensive.txt` bo'yicha tekshiriladi (`OffensiveLanguage`): o'zbek
(lotin va kirill), rus (translit ham) va ingliz tillarida, oddiy hiylalar bilan
birga — harf o'rniga raqam, cho'zilgan harflar, orasiga qo'yilgan belgilar. Bu
ro'yxat bot pulini tozalaydigan `words/bot-excluded-en.txt` dan alohida: u ataylab
keng, bunda esa oddiy so'z va ismni noto'g'ri rad etish o'tkazib yuborishdan
yomonroq (`OffensiveLanguageTest`). Ro'yxatni to'ldirish qoidasi faylning o'zida.
Rad etilgan matn logga yozilmaydi. Jangda o'ynaladigan so'zlar tekshirilmaydi.

**"Yangi so'z" hisobi.** `user_words` jadvali har bir o'yinchi o'ynagan
so'zlarni eslab qoladi, shuning uchun g'alaba ekranidagi son haqiqiy.

---

## Ma'lumotlar bazasi

Flyway migratsiyalari `src/main/resources/db/migration`:

- `users` — profil, Glicko-2 ko'rsatkichlari, statistika, streak,
  `token_generation` (chiqishda oshadi — yuqoriga qarang)
- `friendships` (har yo'nalish uchun bitta qator), `friend_requests`
- `matches`, `match_words` — jang tarixi va zanjir
- `rating_history` — profil grafigi uchun
- `practice_words`, `user_words`
- `admin_audit_log` — admin panelidagi har bir o'zgarish (`users.is_admin` va
  `users.banned_at` bilan birga V9 da qo'shilgan)
- `tournaments`, `tournament_participants`, `tournament_matches` — pulsiz
  yagona eliminatsiya turnirlari (V11). Bracketning har bir bosqichi va slot'i
  turnir boshlanganda bir vaqtda yaratiladi, shuning uchun butun tuzilma
  1-bosqichdanoq ma'lum — keyingi bosqichlar faqat o'yinchi maydonini to'ldiradi.
- `user_blocks`, `user_reports` — bloklash va shikoyatlar (V17). Akkaunt
  o'chirilganda uning bloklari (ikkala yo'nalishda) o'chadi, shikoyatlar esa
  moderatsiya yozuvi sifatida anonim qobiqqa bog'langan holda qoladi.
- V20 faqat ustun (va bitta qisman indeks) qo'shadi: `tournament_matches` ga muddat, kim kelgani va
  `walkover`; `matches` va `team_matches` ga `rated` va `duel_id`; `users` ga
  `terms_accepted_at` va `nickname_locked_until`. O'sha paytda kutib turgan
  turnir janglari migratsiyadan boshlab 24 soat oladi.

- V21 `friendships.friend_id`, `tournament_participants.partner_user_id` va
  `tournaments.created_by_admin_id` ga indeks, `matches` ga `invited` qo'shadi.
- V22 `matches` va `team_matches` ga `player_tournament`, `team_matches` ga
  `among_friends` qo'shadi — reytingli janglarning kunlik cheklari server qayta
  ishga tushgandan keyin ham shulardan sanaladi.
- V23 `pace_signs` (shubhali tezlikdagi janglarning raqamlari) va `pace_reviews`
  (admin qachon ko'rib chiqqani) jadvallarini qo'shadi. Eski janglar
  tekshirilmaydi. Yozuvlar 30 kundan keyin va akkaunt bilan birga o'chadi.
- V24 `admin_second_factors` (adminning kod ilovasi, kaliti shifrlangan) va
  `admin_recovery_codes` (zaxira kodlarning xeshlari) jadvallarini qo'shadi. Undan keyin
  har bir admin panelga kirishdan oldin [ilovani ulaydi](#ikki-bosqichli-kirish).

Taxalluslar registrga bog'liq bo'lmagan holda unikal: `lower(nickname)`
ustidagi unikal indeks. Ikki o'yinchi bir vaqtda bir nomni so'rasa, biri
`409` oladi.

---

## Prodga chiqarishdan oldin

Bitta VPS uchun hammasi tayyor: [`deploy/QOLLANMA.md`](deploy/QOLLANMA.md) —
Caddy bilan HTTPS, baza, zaxira nusxa, yangilash va tiklash. Uni CI'dagi `deploy`
vazifasi har safar boshidan oxirigacha sinaydi. Vaqtinchalik bepul yo'l (Render va
Supabase) — [`deploy/render/QOLLANMA.md`](deploy/render/QOLLANMA.md). Quyidagi ro'yxat
boshqa yo'l bilan o'rnatganda ham amal qiladi:

1. `JWT_SECRET` va `GOOGLE_WEB_CLIENT_ID` ni to'ldiring, `DEV_LOGIN_ENABLED=false`.
   (Sirsiz server ataylab ko'tarilmaydi.)
2. `SPRING_PROFILES_ACTIVE=prod` qiling va `DB_PASSWORD` ga haqiqiy parol
   bering (`openssl rand -base64 24`). `prod` profilida namunaviy `wordbattle`
   paroli bilan server ataylab ko'tarilmaydi — u shu repozitoriyda yozilgan.
   `DEV_LOGIN_ENABLED=true` bilan ham ko'tarilmaydi: `/api/auth/dev` so'ragan
   har kimga parolsiz akkaunt va token beradi.
   `LEGAL_CONTACT_EMAIL` va `LEGAL_OPERATOR_NAME` ni ham haqiqiy qiymatlarga
   almashtiring; production server namunaviy qiymatlar bilan ishga tushmaydi.
   Ilova do'konga chiqqach `APP_STORE_URL` ni ham kiriting.
   Email tasdiqlash va parol tiklash ishlashi uchun `MAIL_HOST`, `MAIL_FROM` ni,
   autentifikatsiya yoqilgan bo'lsa `MAIL_USERNAME` va `MAIL_PASSWORD` ni deploy
   secret'larida sozlang; aks holda `prod` server ishga tushmaydi.
3. HTTPS/WSS terminatsiyasi (nginx yoki cloud LB) qo'ying — ilova release
   build'da cleartext HTTP'ni umuman rad etadi. Proxy ortida
   `FORWARD_HEADERS_STRATEGY=native` qiling va API portini faqat proxy'ga
   oching — [Konfiguratsiya](#konfiguratsiya) dagi "Reverse proxy ortida"ga
   qarang. Proxy asl `Host` ni ham uzatsin: `/t/{id}` sahifasidagi tugma
   shundan yig'iladi.
4. Postgres uchun zaxira nusxa (backup) sozlang.
5. `/actuator/health/readiness` va `/liveness` ni monitoringga ulang.

**Miqyoslash haqida.** Hozirgi versiya bitta instansiya uchun: navbat, onlayn
holat va faol janglar xotirada saqlanadi. Bir nechta nusxa ishga tushirish
kerak bo'lganda `MatchmakingService`, `PresenceService` va `SocketRegistry` ni
Redis'ga ko'chirish kifoya — qolgan mantiq o'zgarmaydi.

---

## Testlar

```bash
./mvnw test
```

- `Glicko2Test` — reyting matematikasi (g'olib ko'tariladi, kuchli raqib
  ustidan g'alaba qimmatroq, deviation chegaralari)
- `NicknamePolicyTest` — taxallus qoidalari va takliflar
- `GoogleAuthServiceTest` — Google imzolagan `idToken` qabul qilinadi;
  boshqa ilova uchun berilgani, o'zgartirilgani va eskirgani rad etiladi
- `JwtServiceTest` — sirsiz yoki namunaviy sir bilan server ko'tarilmasligi
- `DuelSessionTest` — zanjir holati va harflar ketma-ketligi
- `ApiIntegrationTest` — login → taxallus → do'stlik → reyting yo'li
- `DuelWebSocketTest` — ikkita haqiqiy mijoz: juftlanish, noto'g'ri so'zlarning
  rad etilishi, zanjirning sinxronligi, taslim bo'lish va reyting hisobi;
  alohida test bot bilan jangni tekshiradi
- `WireContractTest` — server simda aynan nima yozishi va nimani qabul qilishi:
  REST javoblari, soketning har bir xabari, noto'g'ri JSON va manzilning har xil
  yozilishi. `src/test/resources/contract` dagi javoblar Spring Boot 3.5 dagi
  serverdan yozib olingan: telefonlardagi eski ilovalarni server bilan birga
  o'zgartirib bo'lmaydi. Farq chiqsa fayllarni qayta yozmang — ilova buni ko'tarishi
  aniq bo'lsa, `SINCE_THEN` ga sababi bilan qo'shing.

### Migratsiya testlari

Yuqoridagilarning hammasi H2 da `ddl-auto: create-drop` bilan ishlaydi: sxemani
entity'lardan Hibernate quradi, `db/migration` fayllari esa umuman ochilmaydi.
Prodda teskarisi — sxemani Flyway quradi, Hibernate faqat `validate` qiladi.
Ya'ni H2 suite'i migratsiyalar haqida hech narsa isbotlamaydi, ular esa
birinchi marta prodda ishga tushadi va yiqilsa server umuman ko'tarilmaydi.

Shu bo'shliqni quyidagi testlar yopadi. Ular bitta haqiqiy PostgreSQL 16 ni
bo'lishadi (`MigrationDatabase`):

- `MigrationChainTest` — bo'sh sxemada V1→V24 zanjiri to'liq bajarilishi
  (`baseline-on-migrate: true` V1 ni tashlab ketmasligi ham shu yerda),
  qisman indekslar predikati bilan saqlanishi, qayta `migrate` bo'sh amal
  bo'lishi. Ikkinchi test — **mavjud bazani yangilash**: V2 da ma'lumot
  solinadi, so'ng V3 ustunni tashlaydi, V5 va V6 esa to'la jadvalga `not null`
  ustun qo'shadi. Noldan yaratish bu yo'lni umuman tekshirmaydi.
- `SchemaMatchesEntitiesTest` — server aynan proddagi juftlik bilan ko'tariladi:
  Flyway migratsiya qiladi, Hibernate `validate` qiladi. Entity kutgan, lekin
  migratsiya qo'shmagan ustun faqat shu yerda va prodda chiqadi.

- `ShippedServerTest` — server proddagi `application.yml` ning o'zi bilan ko'tariladi
  (qolgan testlar uni o'qimaydi): Tomcat sozlamalari, tanlangan kutubxona
  versiyalari va PostgreSQL'da sanaladigan cheklovlar.
- `RenderServerTest` — server `render.yaml` dagi o'zgaruvchilar bilan, superuser
  bo'lmagan rolda va alohida sxemada; Supabase'ning `anon` roli hech narsani o'qiy
  olmasligi va manzil cheklovi Render ortida ham har kimniki alohida ekani.
- `CopyDatabaseTest` — `deploy/render/CopyDatabase.java`: ko'chirish, nusxa va tiklash.

```bash
./mvnw test -Dtest='MigrationChainTest,SchemaMatchesEntitiesTest,ShippedServerTest'
```

**Bazani qayerdan oladi.** Docker demoni bo'lsa — Testcontainers, aynan
`docker-compose.yml` dagi `postgres:16-alpine` image'i bilan. Bo'lmasa —
`io.zonky.test:embedded-postgres`: o'sha major versiyadagi haqiqiy PostgreSQL
oddiy Maven artefakti sifatida keladi va oddiy jarayon bo'lib ishga tushadi.
Demon ham, root ham, o'rnatish ham kerak emas. Ikkalasi ham topilmasa test
**skip bo'lmaydi — yiqiladi**, sababini aytib.

Bu ataylab shunday. Ilgari bu testlar `disabledWithoutDocker = true` bilan
turardi va Docker'siz mashinada jimgina skip bo'lardi — yashil natijalar
ro'yxatida bu o'tgandek ko'rinadi. Natijada `MigrationChainTest` dagi
`flyway_schema_history` tekshiruvi noto'g'ri yozilgani (Flyway sxemani o'zi
yaratganda `type=SCHEMA` qatorini qo'shishi hisobga olinmagan edi) uzoq vaqt
sezilmay qoldi: test yozilgan, lekin hech qachon chopilmagan edi.
