# Aturan Kerja — SCRIPT_V4.2

## WAJIB: Tulis rencana berurutan sebelum menyentuh file

Sebelum mengedit `the_forge_v1.lua` atau file apa pun, tulis dulu catatan urutan
seperti ini:

```
RENCANA
1. Baca bagian X (baris A–B), catat isinya
2. Ubah Y: alasan, sebelum -> sesudah
3. Ubah Z: alasan, sebelum -> sesudah
4. Cek dampak ke fungsi lain yang memakai Y/Z
5. Validasi sintaks + batas 200 lokal
6. Jalankan uji yang relevan
7. Push
```

Baru setelah rencana tertulis, kerjakan langkahnya satu per satu. Jangan
melompat ke edit.

## Larangan berdasarkan kesalahan yang sudah terjadi

1. **Jangan ganti nama fungsi massal dengan regex** lalu berharap semua titik
   panggilan ikut berubah. Regex tidak menangkap `pcall(fn,` , `= fn`, atau
   nama di dalam string. Ini pernah merusak Asura dan serangan (0 panggilan).

2. **Jangan potong/tempel file berdasarkan nomor baris** tanpa memeriksa hasilnya.
   Nomor baris bergeser setiap kali ada penyisipan. Ini pernah menghasilkan
   `while` ganda, blok bersarang salah, dan baris `if` hilang.

3. **Jangan klaim "terverifikasi"** kalau yang diuji baru mock buatan sendiri.
   Sebut apa adanya: "diuji di mock" atau "belum diuji di game".

4. **Jangan mengedit untuk fitur yang belum terbukti** (contoh: tombol Retry)
   tanpa data dari log atau uji terpisah.

## Pemeriksaan wajib setiap selesai edit

| Cek | Cara |
|---|---|
| Sintaks Luau | `node check2.js <file>` di harness temp |
| Batas 200 lokal | `node checklocals.js` — harus `LOCALS OK` |
| Titik panggilan utuh | `Select-String` nama fungsi yang diubah, pastikan semua masih valid |
| Regresi | jalankan `test32`, `test81`, `test128`, `test133`, `test151` minimal |

## Alur kerja proyek

- Sumber utama: `the_forge_v1.lua`
- Salinan: `the_forge_v1/the_forge_v1.lua` (samakan setelah edit)
- Push: `.\push.ps1 -Message "..."` — kredensial `ceguq` sudah tersimpan
- Log runtime dibaca dari `%LOCALAPPDATA%\Madium\Workspace\forge_debug.log`
- `print()` dari Madium tidak masuk log Roblox; andalkan `forge_debug.log`

## Data lapangan yang sudah terverifikasi

Jangan menebak ulang, pakai ini:

| Hal | Nilai | Sumber |
|---|---|---|
| Remote serangan | `ToolActivated` → `InvokeServer("Weapon", nil)` | log scan |
| Remote retry | `Vote` → `InvokeServer("Retry")` | uji `test_retry.lua` |
| Sukses retry | nilai balik `true` | forge_debug.log |
| Keluar raid | tombol `GoToIsland` (game keluar sendiri bila diam) | screenshot |
| Raid checkpoint | `RequestTeleport("Raids")` → `(200.87, 82.39, -622.09)` | raid/ALUR_MASUK_RAID.md |
| Raid portal | `(214.06, 84.13, -680.58)` | raid/ALUR_MASUK_RAID.md |
| Raid party | `CreateParty("Tower Of Hell")`, tier 1..15 | raid/ALUR_MASUK_RAID.md |
| Place arena raid | `84980181568016` | log Roblox |
| Tugu Asura | `(144.4, 126.7, 145.7)` | orvix.lua |
| Portal Asura | `(90.762, 128.2, 226.069)` | orvix.lua |
