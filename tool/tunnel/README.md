# Tunnel: domen olinguncha vaqtinchalik manzil

Server uydagi kompyuterda, internetga esa bepul Cloudflare tunneli orqali
chiqadi. Tunnel o'lsa (masalan, kompyuter uxlab qolsa) keyingisining manzili
boshqa bo'ladi. Shu papkadagi skriptlar buni o'zi hal qiladi:

- `watch.sh` tunnelni kuzatadi, o'lganini aniq bilsa yangisini ochadi;
- `publish.sh` yangi manzilni **imzolab**, GitHub'dagi alohida `server-address`
  shoxiga, `server.json` fayliga yozadi (`main` ga tegmaydi, CI ishga
  tushmaydi);
- ilova manzilni o'sha fayldan o'qiydi, imzosini tekshiradi va o'zi qayta
  ulanadi.

GitHub faylni 5 daqiqagacha eski holida berib turadi, shuning uchun telefonlar
yangi manzilga odatda bir necha daqiqada o'tadi.

## Imzo kaliti (bir marta, eng birinchi)

Ilova parollarni shu fayldagi manzilga yuboradi. Imzo bo'lmasa, repoga yoza
olgan odam faylga o'z serverini yozib, ularni yig'ib olar edi. Endi manzil faqat
shu kompyuterdagi kalit bilan imzolanadi, ilova boshqasini qabul qilmaydi.

```bash
tool/tunnel/make_address_key.sh                                          # asosiy kalit
tool/tunnel/make_address_key.sh ~/wordbattle-keys/address-key-spare.pem  # zaxira
```

Har biri ikkita fayl: `.pem` — **maxfiy** kalit, `.pub` — ochiq qismi, u ilova
build'iga ketadi. So'ng:

- zaxiraning `.pem` faylini shifrlangan flesh-diskka ko'chiring va bu
  kompyuterdan o'chiring, `.pub` fayli qolsin. U asosiysi yo'qolgan yoki
  o'g'irlangan kun uchun (pastda);
- asosiy `.pem` ning ham nusxasini kompyuterdan tashqarida saqlang.

⚠️ Kalitda **parol yo'q**: kuzatuvchi yarim tunda ham imzolashi kerak, parol
terib beradigan odam yo'q. Kompyuteringizdagi fayllarni o'qiy olgan odam kalitni
ham oladi, shuning uchun disk shifrlangan bo'lgani yaxshi. Kalit repoga ham,
xabarga ham, bulutga ham qo'yilmaydi.

Kalit bo'lmasa `publish.sh` **hech narsa e'lon qilmaydi** va nima qilishni
aytadi; tunnel esa ishlayveradi. Kalit paydo bo'lgach kuzatuvchi keyingi urinishda
o'zi imzolaydi, uni qayta yoqish shart emas. Hozirgi manzilni darhol imzolash:

```bash
tool/tunnel/publish.sh "$(cat ~/wordbattle-local/tunnel.url)"
```

Kalit yaratilguncha avvalgidek imzosiz e'lon qilib turish uchun sozlamalar
fayliga `TUNNEL_UNSIGNED=1` yoziladi va `TUNNEL_ADDRESS_KEY` olib tashlanadi.
Kalit odatdagi joyida paydo bo'lishi bilan baribir u ishlatiladi. Imzosiz faylni
faqat imzoni tekshirmaydigan eski ilovalar qabul qiladi.

## Sozlash (bir marta)

```bash
cp tool/tunnel/tunnel.env.example ~/.config/wordbattle-tunnel.env   # va ko'rib chiqing
```

`git push` shu kompyuterda parol so'ramasdan ishlashi kerak. Shox birinchi
ishga tushganda o'zi yaratiladi.

## Yoqish

Avval server (`start.sh`), keyin terminalda:

```bash
tool/tunnel/watch.sh        # to'xtatish: Ctrl+C
```

yoki orqa fonda, kompyuterga kirganda o'zi yonadigan qilib:

```bash
mkdir -p ~/.config/systemd/user
sed "s|@REPO@|$PWD|" tool/tunnel/wordbattle-tunnel.service > ~/.config/systemd/user/wordbattle-tunnel.service
systemctl --user daemon-reload
systemctl --user enable --now wordbattle-tunnel
```

`tunnel-start.sh` bilan ochilgan tunnel ishlab turgan bo'lsa (o'sha
`TUNNEL_STATE` papkasida), kuzatuvchi uni davom ettiradi, manzil o'zgarmaydi.

## Ko'rish

```bash
systemctl --user status wordbattle-tunnel
journalctl --user -u wordbattle-tunnel -f      # nima qilayotgani
cat ~/wordbattle-local/tunnel.url              # hozirgi manzil
```

«DIQQAT: manzil e'lon qilinmadi» chiqsa, telefonlar
yangi manzilni bilmaydi. Kuzatuvchi o'zi qayta urinadi. Sababi undan oldingi
qatorda: kalit yo'q yoki `git push` ishlamadi.

## To'xtatish

```bash
systemctl --user stop wordbattle-tunnel        # tunnel ham yopiladi
```

Kuzatuvchi yoniq paytda `tunnel-stop.sh` foyda bermaydi: u yopgan tunnel o'rniga
yangisi ochiladi.

## Ilova

Avval kalitlar, keyin build: ochiq qismlari ilova ichiga yoziladi.

```bash
KEYS="$(cat ~/wordbattle-keys/address-key.pub),$(cat ~/wordbattle-keys/address-key-spare.pub)"
flutter build appbundle --release --build-number=<N> \
  --obfuscate --split-debug-info="$HOME/wordbattle-symbols/<N>" \
  --dart-define=WB_API="$(cat ~/wordbattle-local/tunnel.url)" \
  --dart-define=WB_ADDRESS_URL=https://raw.githubusercontent.com/benxur01/wordbattlemobileapp/server-address/server.json \
  --dart-define=WB_ADDRESS_KEYS="$KEYS"
```

`WB_ADDRESS_KEYS` berilmasa (yoki undagi kalit noto'g'ri bo'lsa) ilova faylga
umuman qaramaydi va faqat `WB_API` ga boradi: tunnel almashgach u ishlamay
qoladi. Debug build buni ishga tushganda konsolga yozadi.

Ilova yana nimani tekshiradi: imzo manzil **va** vaqt ustiga qo'yiladi, oxirgi
ko'rganidan eski vaqtli fayl qabul qilinmaydi (eski faylni qaytarib qo'yish foyda
bermaydi), telefon soati esa hisobga olinmaydi. Telefonda eslab qolingan manzil
ham har safar imzosi bilan tekshiriladi.

GitHub akkauntida ikki bosqichli himoya baribir yoqilgan bo'lsin: faylni buzgan
odam parollarni ololmaydi, lekin ilovani yangi manzildan bexabar qoldira oladi.

## Kalit yo'qolsa yoki o'g'irlansa

1. Zaxira `.pem` ni `~/wordbattle-keys/` ga qaytaring (`chmod 600`) va sozlamalarga
   `TUNNEL_ADDRESS_KEY=~/wordbattle-keys/address-key-spare.pem` yozing. Hozirgi
   manzilni qayta imzolang (yuqoridagi `publish.sh` buyrug'i). O'rnatilgan
   ilovalar zaxirani biladi, ularni yangilash shart emas.
2. Yangi zaxira yarating (boshqa nom bilan) va ilovani **eski kalitsiz** quring:
   `WB_ADDRESS_KEYS="<hozirgi zaxira .pub>,<yangi .pub>"`.
3. Kalit o'g'irlangan bo'lsa yangi versiyani tezroq chiqaring: yangilanmagan
   ilovalar o'g'irlangan kalitga ham ishonaveradi. Bunga repoga yozish huquqi ham
   kerak, shuning uchun GitHub parolini almashtirib, begona kirishlarni yoping.

## Server Render'ga ko'chganda

Render bergan manzil o'zgarmaydi, uni bir marta qo'lda e'lon qilish yetadi
([to'liq tartibi](../../backend/deploy/render/QOLLANMA.md)). Avval kuzatuvchi
to'xtatiladi, aks holda u tunnel manzilini qaytarib yozadi:

```bash
systemctl --user disable --now wordbattle-tunnel
tool/tunnel/publish.sh https://<nom>.onrender.com
```

⚠️ Bu manzilni faqat `onrender.com` ni taniydigan ilova qabul qiladi (2026-yil
29-dekabrdan keyin qurilgani). Eskisi uni e'tiborsiz qoldiradi va o'chgan tunnelda
qoladi: avval yangi versiyani tarqating.

## Domen olinganda

1. Ilovani `WB_ADDRESS_URL` va `WB_ADDRESS_KEYS` siz, `WB_API=https://<domen>`
   bilan quring. Shundan keyin u hech qanday faylga qaramaydi.
2. Eski ilovalar hali tunneldan foydalanadi. Hamma yangilab bo'lguncha
   kuzatuvchini ham, kalitni ham o'chirmang.
3. Keyin: `systemctl --user disable --now wordbattle-tunnel` va
   `git push origin --delete server-address`. Kalitlar endi kerak emas,
   ularni ham o'chirish mumkin.

## Testlar

```bash
tool/tunnel/test/run.sh
```

Internet kerak emas: `cloudflared`, `curl` va `dig` o'rnida soxtalari, GitHub
o'rnida vaqtinchalik papkadagi repo ishlaydi. Kalitlar ham vaqtinchalik papkada
yaratiladi, sizniki ochilmaydi. `flutter test` ham ularni ishga
tushiradi.
