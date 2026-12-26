# Akkauntlarni sinov serveridan ko'chirish

Oddiy `pg_dump` va `restore.sh`. Eski serverda faqat bir martalik nusxa olinadi,
undan boshqa hech narsa o'zgarmaydi.

## Nima kerak

- Yangi server ishlab turgan bo'lsin ([QOLLANMA.md](QOLLANMA.md), 1–5-qadamlar).
- Eski kompyuterda `pg_dump` **16 yoki undan yangi**. Vaqtinchalik server bilan
  faqat baza serverining o'zi kelgan, `pg_dump` unda yo'q. Ubuntu 24.04 da:

  ```bash
  sudo apt install postgresql-client-16
  ```

- Eski bazaning porti, nomi, foydalanuvchisi va paroli. Ular eski serverni
  ishga tushiradigan sozlamada (`DB_URL`, `DB_USER`, `DB_PASSWORD`).

## Qadamlar

1. **Eski ilova serverini to'xtating, bazani emas.** Aks holda nusxadan keyin
   ochilgan akkauntlar yo'qoladi. Shu paytdan o'yin yangi server ishga
   tushguncha ishlamaydi.
2. **Nusxa oling** (eski kompyuterda; parolni o'zi so'raydi):

   ```bash
   pg_dump -h 127.0.0.1 -p PORT -U FOYDALANUVCHI -d BAZA \
     --format=custom --no-owner --no-privileges -f eski.dump
   pg_restore --list eski.dump | grep -c 'TABLE DATA'
   ```

   Ikkinchi buyruq noldan katta son chiqarishi kerak.
3. **Yangi serverga o'tkazing** (eski kompyuterda):

   ```bash
   scp eski.dump root@SERVER:/tmp/
   ssh root@SERVER 'install -o wordbattle -m 600 /tmp/eski.dump /var/backups/wordbattle/ && rm /tmp/eski.dump'
   ```

4. **Avval sinab ko'ring** (yangi serverda, `wordbattle` foydalanuvchisida):

   ```bash
   cd /opt/wordbattle/backend/deploy
   ./restore.sh /var/backups/wordbattle/eski.dump
   ```

   Akkauntlar va janglar soni eskisidagidek bo'lsin.
5. **O'rniga qo'ying:**

   ```bash
   ./restore.sh --live /var/backups/wordbattle/eski.dump
   ```

   Yangi server ishga tushayotganda yetishmayotgan migratsiyalarni o'zi qo'shadi.
6. Ilovada kirib tekshiring, so'ng nusxani ikkala joyda o'chiring — unda hamma
   o'yinchining ma'lumoti bor:

   ```bash
   rm /var/backups/wordbattle/eski.dump     # yangi serverda
   rm eski.dump                             # eski kompyuterda
   ```

## Bilib qo'ying

- `JWT_SECRET` yangi, shuning uchun hamma **bir marta qaytadan kiradi**.
  Taxalluslar, parollar, reyting va do'stlar joyida qoladi.
- Yangi `.env` dagi pochta, domen va administrator raqami eski bazadan kelmaydi.
  Administrator huquqi esa bazada, u ko'chadi.
- Telefondagi ilova eski manzilga qaraydi: yangi manzil bilan yig'ilgan versiya
  kerak ([QOLLANMA.md](QOLLANMA.md), 8-qadam).
