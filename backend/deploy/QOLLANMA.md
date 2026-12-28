# Serverni ishga tushirish va yuritish

Bitta VPS, bitta domen, bitta server. Yangi serverda buyruqlar tartib bilan
bajariladi; `DOMEN` va `SERVER` (serverning IP manzili) o'rniga o'zingiznikini
yozing.

Serverda ikki foydalanuvchi bor: `root` — faqat `setup.sh` uchun, `wordbattle` —
qolgan hamma ish uchun. Ikkinchisiga o'tish:

```bash
sudo -iu wordbattle
cd /opt/wordbattle/backend/deploy
```

**«Papkada» deyilgan joyda shu ikki buyruqdan keyingi holat nazarda tutiladi.**

## Ishga tushirish

### 1. VPS

Ubuntu **24.04**, kamida 2 GB RAM, 30 GB disk, ochiq IPv4 manzil. Kompyuteringizda
SSH kaliti bo'lmasa yarating va serverga o'rnating:

```bash
ssh-keygen -t ed25519
ssh-copy-id root@SERVER
ssh root@SERVER
```

### 2. Domen

Domen sotuvchisining DNS sahifasida bitta yozuv: turi **A**, qiymati — serverning
IPv4 manzili. **AAAA yozuvini qo'ymang**: server IPv6 ni qabul qilmaydi. Yozuv
tarqalganini tekshiring (IP chiqishi kerak, ba'zan bir necha soat kutiladi):

```bash
nslookup DOMEN
```

### 3. Serverni tayyorlash (root)

```bash
apt-get update && apt-get install -y git
git clone https://github.com/benxur01/wordbattlemobileapp.git /opt/wordbattle
cd /opt/wordbattle/backend/deploy
./setup.sh
```

SSH'ga parol bilan kirishni o'chirish (tavsiya etiladi, kalit bilan kamida bir
marta kirgan bo'lishingiz kerak):

```bash
./setup.sh --ssh-keys-only
```

Bu oynani yopmay, yangi oynada kirib ko'ring. Kira olmasangiz, eski oynada:
`rm /etc/ssh/sshd_config.d/00-wordbattle.conf && systemctl reload ssh`.

### 4. Sozlamalar

`wordbattle` ga o'ting (yuqoridagi ikki buyruq), so'ng:

```bash
./init-env.sh
```

Domen, aloqa emaili, xizmat egasining nomi va pochta (SMTP) so'raladi. Gmail bo'lsa
oddiy parol emas, «ilova paroli» kerak. `.env` ning nusxasini parol menejeriga
saqlang.

### 5. Yoqish

```bash
docker compose up -d --build
docker compose ps
```

Birinchi yig'ish 5–15 daqiqa oladi. `ps` da uchala qator ham `healthy` bo'lsin.
Bo'lmasa: `docker compose logs app`.

### 6. Tekshirish

O'z kompyuteringizdan:

| Buyruq | Natija |
|---|---|
| `curl https://DOMEN/actuator/health` | `{"status":"UP"…}` |
| `curl -I http://DOMEN/` | `308`, `Location: https://…` |
| `curl -I https://DOMEN/actuator/info` | `404` |
| brauzerda `https://DOMEN/privacy` | sizning nomingiz va emailingiz |
| brauzerda `https://DOMEN/delete-account` | ochiladi |

Papkada zaxirani ham sinang: birinchi buyruq faylning yo'lini chiqaradi,
ikkinchisiga shuni bering.

```bash
./backup.sh
./restore.sh /var/backups/wordbattle/wordbattle-SANA.dump
```

### 7. Eski akkauntlar

Sinov serveridagi akkauntlar kerak bo'lsa, hozir ko'chiring:
[move-data.md](move-data.md).

### 8. Ilova yangi manzilga

Kompyuteringizda, repo papkasida. Raqam Play'dagi oxirgisidan katta bo'lsin:

```bash
ORG_GRADLE_PROJECT_wbLinkHost=DOMEN flutter build appbundle --release \
  --build-number=RAQAM \
  --dart-define=WB_API=https://DOMEN \
  --dart-define=WB_LINK_HOST=DOMEN
```

Yuklash va Google OAuth client'lari:
[docs/play/README.md](../../docs/play/README.md), 4 va 5-qadamlar.

Turnir havolalari ilovada ochilishi uchun Play Console → **App signing** dagi
SHA-256 ni `.env` ga yozing va qo'llang:

```bash
nano .env                    # ASSETLINKS_SHA256='AA:BB:…'
docker compose up -d
curl https://DOMEN/.well-known/assetlinks.json
```

### 9. Birinchi administrator

Ilovada ro'yxatdan o'ting, so'ng papkada raqamingizni toping va `.env` ga yozing:

```bash
docker compose exec db psql -U wordbattle -c "select id, nickname from users where nickname = 'TAXALLUS'"
nano .env                    # ADMIN_BOOTSTRAP_USER_ID='RAQAM'
docker compose up -d
```

Admin panelni kompyuteringizda yig'ib, serverga ko'chiring:

```bash
flutter build web -t lib/main_admin.dart --base-href /admin/ --no-web-resources-cdn --dart-define=WB_API=https://DOMEN
scp -r build/web/. root@SERVER:/opt/wordbattle/backend/deploy/admin/
```

U `https://DOMEN/admin/` da ochiladi. Google bilan kirish uchun Cloud Console'dagi
**Web** client'ning «Authorized JavaScript origins» iga `https://DOMEN` ni qo'shing;
parol bilan kirish usiz ham ishlaydi.

### 10. Nusxalar serverdan tashqarida ham bo'lsin

Server yonsa, undagi nusxalar ham ketadi. **O'z kompyuteringizda** kalit yarating
([age](https://github.com/FiloSottile/age)):

```bash
age-keygen -o wordbattle-zaxira.txt
```

Bu fayl maxfiy: yo'qolsa, nusxalar ochilmaydi. U chiqargan `age1…` ochiq kalitni
serverdagi `.env` ga (`BACKUP_AGE_RECIPIENT`) yozing. Keyin papkada:

```bash
cp backup-upload.sh.example backup-upload.sh
chmod +x backup-upload.sh
nano backup-upload.sh        # rclone yoki scp qatorini oching
./backup.sh
```

## Kundalik ish (papkada)

| Nima | Buyruq |
|---|---|
| Holat | `docker compose ps` |
| Server jurnali | `docker compose logs --tail 100 app` (jonli: `-f` qo'shing) |
| HTTPS jurnali | `docker compose logs --tail 100 caddy` |
| Disk va xotira | `df -h /` · `free -h` · `docker stats --no-stream` |
| Oxirgi nusxalar | `ls -lh /var/backups/wordbattle` |
| Tungi nusxa ishladimi | `systemctl status wordbattle-backup.service` · `systemctl list-timers wordbattle-backup.timer` |
| Qayta yoqish | `docker compose restart app` |
| `.env` dan keyin | `docker compose up -d` |
| Yangilash | `./update.sh` |

- **Yangilash** avval nusxa oladi, yig'adi, serverni bir daqiqacha to'xtatadi.
  Kam odam o'ynaydigan paytda qiling. Yangi versiya yurmasa, avvalgisi o'zi
  qaytadi. Baza migratsiyasi qaytmaydi — kerak bo'lsa, skript aniq buyruqni yozadi.
- **Oyda bir marta:** `./restore.sh` bilan oxirgi nusxani sinang va root'da
  `apt-get update && apt-get upgrade`. Docker yangilansa, server bir necha soniya
  o'chib yonadi. `/var/run/reboot-required` paydo bo'lsa: `reboot`, qolgani o'zi
  yoqiladi.
- **Tashqi kuzatuv:** UptimeRobot kabi xizmatga
  `https://DOMEN/actuator/health` ni bering.
- **Tiklash** (ishlab turgan baza o'rniga): `./restore.sh --live NUSXA`. Undan keyin
  nusxadan so'ng o'chirilgan akkauntlarni admin paneldan **qayta o'chiring**.

## Ishlamay qolsa

1. `docker compose ps` — qaysi biri `healthy` emas?
2. **Hech biri yo'q:** `docker compose up -d`. Docker'ning o'zi o'chgan bo'lsa,
   root'da: `systemctl restart docker`.
3. **`app` qayta-qayta yonyapti:** `docker compose logs --tail 50 app`. Sababi
   odatda oxirgi qatorlarda o'zbekcha yozilgan (`.env` dagi qiymat). Hozirgina
   yangilagan bo'lsangiz: `git log -3 --oneline`, so'ng
   `./update.sh AVVALGI-COMMIT`.
4. **`db` ishlamayapti:** `df -h /`. Disk to'lgan bo'lsa: `docker image prune -a`
   va root'da `journalctl --vacuum-size=200M`. **Hech qachon**
   `docker compose down -v` qilmang: `-v` bazani o'chiradi.
5. **Hammasi `healthy`, lekin sayt ochilmaydi:** `nslookup DOMEN` serverning IP
   manzilini ko'rsatyaptimi? `docker compose logs caddy` da `certificate` xatosi
   bormi? VPS panelida 80 va 443-portlar ochiqmi?
6. **Hamma «Juda ko'p urinish» oladi:** ko'p o'yinchi bitta manzildan kirayotgan
   bo'lishi mumkin (mobil operator, maktab). `.env` ga `AUTH_ATTEMPT_BURST='60'`
   qo'shing, `docker compose up -d`. «Juda ko'p so'rov» deyilsa —
   `REQUESTS_PER_ADDRESS_BURST='1000'` va `REQUESTS_PER_ADDRESS_PER_SECOND='300'`.
7. **Bitta o'yinchi parolini to'g'ri kiritsa ham «Juda ko'p urinish» oladi:**
   kimdir uning parolini taxmin qilyapti. «Parolni unutdim» orqali yangi parol
   qo'ysa, darhol kiradi; kirib turgan telefonlariga bu ta'sir qilmaydi.
8. **Kodlar hech kimga kelmayapti:** jurnalda `allowance of recovery letters` bormi?
   Kunlik chegara tugagan: `.env` ga kattaroq `MAIL_CODES_PER_DAY` (pochta
   xizmati ruxsat berganidan oshirmang).

9. **Administrator kod ilovasini ham, zaxira kodlarini ham yo'qotdi:** papkada,
   raqam o'rniga uning `users.id` si:

   ```bash
   docker compose stop app
   docker compose run --rm -e ADMIN_SECOND_FACTOR_RESET_USER_ID=RAQAM app
   # «ikki bosqichli kirish va zaxira kodlar o'chirildi» chiqqach: Ctrl+C
   docker compose up -d
   ```

   So'ng ilova qaytadan ulanadi: [backend/README.md](../README.md#ikki-bosqichli-kirish),
   «Ikki bosqichli kirish».

### `.env` yo'qolsa

Saqlangan nusxasini joyiga qo'ying (`chmod 600 .env`). U ham bo'lmasa:

```bash
./init-env.sh --db-exists
docker compose up -d
```

Ma'lumotlar joyida qoladi, hamma o'yinchi bir marta qaytadan kiradi.

### Server butunlay yo'qolsa

Yangi VPS'da 1–5-qadamlar, DNS'ni yangi manzilga buring. Tashqaridagi nusxani
kompyuteringizda oching, serverga ko'chirib tiklang:

```bash
age -d -i wordbattle-zaxira.txt -o tiklash.dump wordbattle-SANA.dump.age
scp tiklash.dump root@SERVER:/tmp/
ssh root@SERVER 'install -o wordbattle -m 600 /tmp/tiklash.dump /var/backups/wordbattle/ && rm /tmp/tiklash.dump'
```

Papkada: `./restore.sh --live /var/backups/wordbattle/tiklash.dump`.
