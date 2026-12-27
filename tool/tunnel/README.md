# Tunnel: domen olinguncha vaqtinchalik manzil

Server uydagi kompyuterda, internetga esa bepul Cloudflare tunneli orqali
chiqadi. Tunnel o'lsa (masalan, kompyuter uxlab qolsa) keyingisining manzili
boshqa bo'ladi. Shu papkadagi skriptlar buni o'zi hal qiladi:

- `watch.sh` tunnelni kuzatadi, o'lganini aniq bilsa yangisini ochadi;
- `publish.sh` yangi manzilni GitHub'dagi alohida `server-address` shoxiga,
  `server.json` fayliga yozadi (`main` ga tegmaydi, CI ishga tushmaydi);
- ilova manzilni o'sha fayldan o'qiydi va o'zi qayta ulanadi.

GitHub faylni 5 daqiqagacha eski holida berib turadi, shuning uchun telefonlar
yangi manzilga odatda bir necha daqiqada o'tadi.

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

«DIQQAT: manzil e'lon qilinmadi» chiqsa, `git push` ishlamayapti: telefonlar
yangi manzilni bilmaydi. Kuzatuvchi o'zi qayta urinadi.

## To'xtatish

```bash
systemctl --user stop wordbattle-tunnel        # tunnel ham yopiladi
```

Kuzatuvchi yoniq paytda `tunnel-stop.sh` foyda bermaydi: u yopgan tunnel o'rniga
yangisi ochiladi.

## Ilova

```bash
flutter build appbundle --release --build-number=<N> \
  --dart-define=WB_API=$(cat ~/wordbattle-local/tunnel.url) \
  --dart-define=WB_ADDRESS_URL=https://raw.githubusercontent.com/benxur01/wordbattlemobileapp/server-address/server.json
```

⚠️ Faylni o'zgartira olgan odam o'yinchilarning parollarini o'ziga yo'naltira
oladi. GitHub akkauntida ikki bosqichli himoya yoqilgan bo'lsin, repoga yozish
huquqini hech kimga bermang.

## Domen olinganda

1. Ilovani `WB_ADDRESS_URL` siz, `WB_API=https://<domen>` bilan quring. Shundan
   keyin u hech qanday faylga qaramaydi.
2. Eski ilovalar hali tunneldan foydalanadi. Hamma yangilab bo'lguncha
   kuzatuvchini o'chirmang.
3. Keyin: `systemctl --user disable --now wordbattle-tunnel` va
   `git push origin --delete server-address`.

## Testlar

```bash
tool/tunnel/test/run.sh
```

Internet kerak emas: `cloudflared`, `curl` va `dig` o'rnida soxtalari, GitHub
o'rnida vaqtinchalik papkadagi repo ishlaydi. `flutter test` ham ularni ishga
tushiradi.
