# Vaqtinchalik bepul server: Render va Supabase

Server Render'da, baza Supabase'da, ikkalasi ham Frankfurtda va bepul. Bu sinov
uchun: doimiy server VPS'da bo'ladi ([../QOLLANMA.md](../QOLLANMA.md)).

**Nimaga rozi bo'lyapsiz:**

- 15 daqiqa hech kim o'ynamasa server uxlaydi. Keyingi odam uni uyg'otadi va
  **bir necha daqiqa kutadi**: ilova «Server uyg'onmoqda» deb yozib turadi.
- Bepul Render'dan pochta ketmaydi (25, 465, 587-portlar yopiq): emailni tasdiqlash
  va parolni tiklash ishlamaydi. Parolini unutgan o'yinchi kira olmaydi.
- Supabase bepul tarifida zaxira nusxa yo'q: uni [o'zingiz olasiz](#zaxira-nusxa).

**Kim nima qiladi.** Akkaunt ochish, parollarni o'ylab topish va nusxalash, maxfiy
qiymatlarni saytga qo'yish, ilovani Play'ga yuklash — faqat siz. Tugmani topish,
kompyuterdagi buyruqlar, jurnalni o'qish, xatoni topish — yordamchi ham qila oladi.
Parol va kalitlarni **unga ham yozmang**.

Tugma nomlari 2026-yil dekabrdagi hujjatlardan; saytda biroz boshqacha bo'lishi mumkin.

## 1. Supabase: baza

1. [supabase.com](https://supabase.com) → ro'yxatdan o'ting → **New project**:
   - **Project name**: `wordbattle`;
   - **Database password**: **Generate a password**, darhol parol menejeriga saqlang;
   - **Region**: **Central EU (Frankfurt)**;
   - **Enable Data API** so'ralsa, o'chiring.
2. **Integrations → Data API** ni oching, **Enable Data API** o'chiq tursin. U bazani
   internetga ochadi, o'yinga kerak emas.
3. **Settings → Database → SSL Configuration**: **Enforce SSL on incoming
   connections** ni yoqing va sertifikatni yuklab oling. Uni shu yerga qo'ying
   (yuklangan faylning nomi boshqacha bo'lsa, o'shani yozing):

   ```bash
   mv ~/Downloads/prod-ca-*.crt ~/.config/wordbattle-supabase.crt
   ```

4. Yuqoridagi **Connect → Session pooler**. Ikki narsani yozib oling: manzil
   (`aws-….pooler.supabase.com`, porti **5432**) va foydalanuvchi (`postgres.…`).

`DB_URL` shulardan yig'iladi. Boshida `jdbc:` bor, parol esa ichida **yo'q**:

```text
jdbc:postgresql://MANZIL:5432/postgres?sslmode=verify-full&sslrootcert=/etc/secrets/supabase.crt
```

`sslmode=require` yetmaydi: u aloqani shifrlaydi, lekin kim javob berayotganini
tekshirmaydi, server esa birinchi bo'lib parolni aytadi. `verify-full` sertifikatni
solishtiradi. Usiz, `public` sxemasi yoki 6543-port bilan server ishga tushmaydi va
sababini jurnalga yozadi.

## 2. Render: server

1. [render.com](https://render.com) → GitHub bilan kiring → **New → Blueprint** →
   `wordbattlemobileapp` yonida **Connect**. Branch: `main`. Bepulligiga ishonch
   hosil qiling: ro'yxatda faqat bitta xizmat, **Free**.
2. So'ralgan qiymatlarni kiriting:

   | O'zgaruvchi | Qayerdan |
   |---|---|
   | `DB_URL` | 1-qadamda yig'ilgan qator |
   | `DB_USER` | Supabase → Connect → Session pooler (`postgres.…`) |
   | `DB_PASSWORD` | parol menejeri (1-qadam) |
   | `JWT_SECRET` | hozirgi serverniki: `~/wordbattle-local/env` ni matn muharririda oching, `JWT_SECRET=` dan keyingi qiymat (atrofidagi qo'shtirnoqsiz). Boshqasi bo'lsa, hamma chiqib ketadi va administratorning kod ilovasi ishlamay qoladi |
   | `LEGAL_CONTACT_EMAIL` | aloqa emaili, `/privacy` da hammaga ko'rinadi |
   | `LEGAL_OPERATOR_NAME` | xizmat egasining nomi, u yerda ham |

   Qolganlari [`render.yaml`](../../../render.yaml) da tayyor ([ro'yxati](#qolgan-ozgaruvchilar)).
3. **Deploy Blueprint**. Birinchi urinish **xato bilan tugaydi** — sertifikat hali yo'q.
4. Xizmat → **Environment → Secret Files → Add file**: nomi `supabase.crt`, ichiga
   `~/.config/wordbattle-supabase.crt` ning matni. **Save and deploy**.
5. Blueprint → **Settings → Auto Sync: No**. Aks holda GitHub'dagi `render.yaml`
   o'zgarishi serverni o'yin o'rtasida almashtirib qo'yadi.

Yig'ish 5–15 daqiqa, ishga tushish yana bir necha daqiqa. **Logs** da
`Started WordBattleApplication` chiqsin. O'zbekcha xato chiqsa, unda nima qilish yozilgan.

## 3. Tekshirish

`NOM` — xizmat sahifasining tepasidagi manzil.

| Nima | Natija |
|---|---|
| brauzerda `https://NOM.onrender.com/actuator/health` | `{"status":"UP"…}` |
| `https://NOM.onrender.com/actuator/info` | `404` |
| `https://NOM.onrender.com/privacy` | nomingiz va emailingiz |
| Supabase → **Table Editor**, sxema `public` | bo'sh; jadvallar `wordbattle` da |

### Manzil tekshiruvi

Kirishga urinishlar har bir manzil uchun alohida sanaladi. Render o'yinchining manzilini
qanday uzatishini hujjatlashtirmagan, shuning uchun bir marta tekshiriladi. Telefonning
mobil interneti kerak bo'ladi:

```bash
backend/deploy/render/check-address.sh https://NOM.onrender.com
```

| Natija | Ma'nosi | Nima qilinadi |
|---|---|---|
| a va b YAXSHI | hammasi joyida | davom eting |
| b YOMON | server proxy'ning manzilini ko'ryapti, hamma o'yinchining hisobi bitta | Environment'ga `SERVER_TOMCAT_REMOTEIP_REMOTE_IP_HEADER` = `CF-Connecting-IP` qo'shing, **Save and deploy**, qayta tekshiring |
| a YOMON (`X-Forwarded-For`) | istagan odam cheklovni aylanib o'tadi | o'shaning o'zi |
| a YOMON (`CF-Connecting-IP`) | | qo'shilgan o'zgaruvchini olib tashlang |
| baribir YOMON | | manzilni e'lon qilmang, natijani yordamchiga ko'rsating |
| NOMA'LUM, TEKSHIRILMADI | ikkinchi qismi ulgurmadi | qaytadan |

## 4. Akkauntlarni ko'chirish

Bir vaqtda **bitta server** ishlasin: ikkitasi bitta o'yinchining jangini talashadi.

1. Render: xizmat → **Settings → Suspend Web Service**.
2. Hozirgi serverni to'xtating, bazasini emas. Shu paytdan o'yin ishlamay turadi:

   ```bash
   systemctl --user disable --now wordbattle-tunnel
   kill "$(cat ~/wordbattle-local/server.pid)"
   ```

3. Ko'chiring (repo papkasida; Supabase parolini o'zi so'raydi):

   ```bash
   export JAVA_HOME=/snap/pycharm/current/jbr
   set -a; . ~/wordbattle-local/env; set +a
   export FROM_URL="$DB_URL" FROM_USER="$DB_USER" FROM_PASSWORD="$DB_PASSWORD"
   export TO_URL='jdbc:postgresql://MANZIL:5432/postgres?sslmode=verify-full&sslrootcert='"$HOME/.config/wordbattle-supabase.crt"
   export TO_USER='postgres.…' TO_SCHEMA=wordbattle
   backend/deploy/render/copy-database.sh
   ```

   Oxirida «hamma jadval solishtirildi, farq yo'q» chiqsin. Chiqmasa, hech narsa
   ko'chmagan, qayta urinsa bo'ladi. «har xil migratsiyada» desa, hozirgi server eskiroq:
   avval uni yangilab bir marta ishga tushiring. «nishon bo'sh emas» desa, Render'dagi
   serverda kimdir ro'yxatdan o'tgan.
4. Eski bazani ham to'xtating (`~/wordbattle-local/stop.sh`), o'chirmang. Oynani yoping:
   unda parollar qoldi.
5. Render: **Resume Web Service**. Eski akkaunt bilan kirib ko'ring (6-qadamdagi ilova bilan).

## 5. Admin panel

Render'da panel yopiq (`ADMIN_LOCAL_ONLY`), kod ilovasi ham faqat serverning o'z
mashinasida ulanadi. Shuning uchun panel uchun server kompyuterda, **o'sha baza bilan**
ishga tushiriladi. Bir marta:

```bash
install -m 600 backend/deploy/render/render.env.example ~/.config/wordbattle-render.env
nano ~/.config/wordbattle-render.env        # manzil, foydalanuvchi, NOM
(cd backend && JAVA_HOME=/snap/pycharm/current/jbr ./mvnw -q package -DskipTests)
```

Har safar:

1. Render: **Suspend Web Service**. O'yin to'xtaydi.
2. `JAVA_HOME=/snap/pycharm/current/jbr backend/deploy/render/panel.sh` — baza paroli va
   `JWT_SECRET` ni so'raydi.
3. Boshqa oynada u ko'rsatgan `flutter run …` buyrug'i. Taxallus va parol bilan kiring.
   Birinchi marta kod ilovasini ulang va zaxira kodlarni saqlang
   ([tartibi](../../README.md#ikki-bosqichli-kirish)). Hozirgi serverda ulangan bo'lsa,
   u ham ko'chgan.
4. Ikkala oynada Ctrl+C, Render: **Resume Web Service**.

## 6. Ilova va manzil

⚠️ O'rnatilgan ilovalar `onrender.com` ni **tanimaydi**. Avval yangi versiya, keyin manzil.

1. Yangi versiyani quring (`RAQAM` — Play'dagi oxirgisidan katta) va ichki sinovga
   yuklang ([docs/play](../../../docs/play/README.md)):

   ```bash
   KEYS="$(cat ~/wordbattle-keys/address-key.pub),$(cat ~/wordbattle-keys/address-key-spare.pub)"
   flutter build appbundle --release --build-number=RAQAM \
     --obfuscate --split-debug-info="$HOME/wordbattle-symbols/RAQAM" \
     --dart-define=WB_API=https://NOM.onrender.com \
     --dart-define=WB_ADDRESS_URL=https://raw.githubusercontent.com/benxur01/wordbattlemobileapp/server-address/server.json \
     --dart-define=WB_ADDRESS_KEYS="$KEYS"
   ```

2. Manzilni e'lon qiling, bir marta. Kuzatuvchi o'chiq bo'lsin (4-qadam):

   ```bash
   tool/tunnel/publish.sh https://NOM.onrender.com
   ```

3. Sinovchilarga ilovani yangilashni ayting: yangilamagani serverni topa olmaydi.

## Zaxira nusxa

**Haftada bir marta** (server ishlab tursa ham bo'ladi; sozlama — 5-qadamda):

```bash
JAVA_HOME=/snap/pycharm/current/jbr backend/deploy/render/backup.sh
```

Har biri `~/wordbattle-zaxira` da alohida papka, unda hamma o'yinchining ma'lumoti:
hech kimga bermang. 14 kundan eskisini skript yangisini olgach o'chiradi — maxfiylik
siyosati shuni va'da qiladi. Zaxira olishni to'xtatsangiz, eskilarini qo'lda o'chiring.

**Tiklash.** `backup.sh --open PAPKA-NOMI` nusxani ochib, `FROM_…` qatorlarini
chiqaradi. Ularni boshqa oynada bajaring va 4-qadamdagi `TO_…` bilan
`copy-database.sh` ni ishga tushiring. Nishon bo'sh bo'lishi shart: Supabase'da yangi
loyiha oching. Nusxadan keyin o'chirilgan akkauntlarni qayta o'chiring.

## Nima bo'lganda nima bo'ladi

| Hodisa | Nima bo'ladi | Nima qilasiz |
|---|---|---|
| 15 daqiqa jimlik | server uxlaydi, birinchi odam uyg'otadi | hech narsa |
| Render'da oyiga 750 soat | bitta xizmatga yetadi (oy — 744 soat) | ikkinchi bepul xizmat ochmang |
| Oyiga 5 GB trafik tugasa | karta ulanmagan bo'lsa, server oy oxirigacha to'xtaydi | Render email yuboradi; kartani ulamang |
| Supabase'da bir hafta jimlik | baza to'xtaydi, server ishga tushmaydi. Oldindan email keladi | Supabase → loyiha → **Resume project**, keyin Render → **Manual Deploy → Restart service** |
| Baza 500 MB dan oshsa | yozib bo'lmay qoladi | Supabase → **Reports** da kuzating |
| Render serverni o'zi qayta yoqsa | ketayotgan janglar bekor bo'ladi, akkauntlarga ta'sir qilmaydi | hech narsa |

**Yangilash:** xizmat → **Manual Deploy → Deploy latest commit**, hech kim
o'ynamayotganda: bir daqiqacha eski va yangi server birga ishlaydi, ketayotgan janglar
buziladi.

**Pochta kerak bo'lsa:** 2525-portda ishlaydigan SMTP xizmati (masalan, Brevo) bilan
Environment'ga `MAIL_HOST`, `MAIL_PORT`=`2525`, `MAIL_USERNAME`, `MAIL_PASSWORD`,
`MAIL_FROM` qo'shiladi.

## Kompyuterga qaytish

1. Render: **Suspend Web Service**.
2. Kompyuterdagi bazani yoqing: `~/wordbattle-local/start.sh`, so'ng
   `kill "$(cat ~/wordbattle-local/server.pid)"`.
3. Ma'lumotni **yangi** bazaga qaytaring, eskisi joyida qoladi:

   ```bash
   export JAVA_HOME=/snap/pycharm/current/jbr
   set -a; . ~/wordbattle-local/env; set +a
   export TO_URL="${DB_URL%/*}/wordbattle_qaytgan" TO_USER="$DB_USER" TO_PASSWORD="$DB_PASSWORD" TO_SCHEMA=public
   export FROM_URL='…' FROM_USER='postgres.…' FROM_SCHEMA=wordbattle   # 4-qadamdagi TO_ qiymatlari
   backend/deploy/render/copy-database.sh --create
   ```

   «permission denied to create database» chiqsa, yordamchiga ko'rsating.
4. `~/wordbattle-local/env` dagi `DB_URL` da baza nomini `wordbattle_qaytgan` qiling,
   `start.sh`, `systemctl --user enable --now wordbattle-tunnel`. Kuzatuvchi yangi tunnel
   manzilini o'zi e'lon qiladi, ilovani yangilash shart emas.

## Qolgan o'zgaruvchilar

Hammasi `render.yaml` da, o'zgartirish shart emas:

| O'zgaruvchi | Qiymat | Nega |
|---|---|---|
| `SPRING_PROFILES_ACTIVE`, `DEV_LOGIN_ENABLED` | `prod`, `false` | haqiqiy server, parolsiz kirish yo'q |
| `ADMIN_SECOND_FACTOR`, `ADMIN_LOCAL_ONLY` | `true` | panel kod so'raydi va faqat kompyuterda ochiladi |
| `WS_TOKEN_IN_QUERY` | `false` | token manzilga, u orqali jurnallarga tushmasin |
| `MANAGEMENT_ENDPOINTS_WEB_EXPOSURE_INCLUDE` | `health` | server o'zi haqida boshqa narsa aytmaydi |
| `FORWARD_HEADERS_STRATEGY`, `TRUSTED_PROXIES` | `native`, `cloudflare` | o'yinchining manzili ([tekshiruvi](#manzil-tekshiruvi)) |
| `SERVER_TOMCAT_THREADS_MAX`, `DB_POOL_MAX`, `DB_POOL_MIN_IDLE` | `40`, `5`, `1` | 512 MB xotira va Supabase'ning 15 ta ulanishi |
| `DB_SCHEMA` | `wordbattle` | jadvallar internetga ochiq `public` da bo'lmasin |
| `MAIL_REQUIRED`, `MANAGEMENT_HEALTH_MAIL_ENABLED` | `false` | pochtasiz ishlasin, `health` shu sababli yiqilmasin |

`CORS_ALLOWED_ORIGINS` berilmagan: brauzerdagi begona sayt API'ni chaqira olmaydi.
