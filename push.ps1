# ============================================================
# push.ps1 - Commit & push the_forge_v1.lua ke GitHub
# ------------------------------------------------------------
# Cara pakai (dari folder SCRIPT_V4.2):
#   .\push.ps1
#   .\push.ps1 -Message "tambah fitur raid"
#
# Kredensial sudah tersimpan (akun ceguq), jadi push berjalan tanpa
# dialog. Skrip ini tidak akan menggantung: kalau kredensial hilang,
# ia gagal cepat dan memberi tahu apa yang harus dilakukan.
# ============================================================
param(
    [string]$Message = ""
)

$ErrorActionPreference = "Continue"

# Jangan pernah membuka dialog login di tengah push. Kalau kredensial
# hilang, kita ingin gagal cepat, bukan menggantung menunggu jendela.
$env:GCM_INTERACTIVE = "never"
$env:GIT_TERMINAL_PROMPT = "0"

$repo = "E:\Project_Script\SCRIPT_V4.2"
Set-Location $repo

# --- Pastikan ini repo git yang benar ---
if (-not (Test-Path ".git")) {
    Write-Host "Bukan repo git. Jalankan setup dulu." -ForegroundColor Red
    exit 1
}

# --- Cek ada perubahan? ---
$status = git status --porcelain
if ([string]::IsNullOrWhiteSpace($status)) {
    Write-Host "Tidak ada perubahan. Repo sudah terbaru." -ForegroundColor Yellow
    exit 0
}

# --- Pesan commit otomatis ---
if ([string]::IsNullOrWhiteSpace($Message)) {
    $Message = "Update the_forge_v1.lua " + (Get-Date -Format "yyyy-MM-dd HH:mm")
}

Write-Host "Perubahan terdeteksi:" -ForegroundColor Cyan
git status --short

Write-Host "`nCommit..." -ForegroundColor Cyan
git add -A
git commit -m $Message

if ($LASTEXITCODE -ne 0) {
    Write-Host "`nCommit gagal (kode $LASTEXITCODE)." -ForegroundColor Red
    exit 1
}

Write-Host "`nPush ke GitHub..." -ForegroundColor Cyan
git push origin main 2>&1 | ForEach-Object { Write-Host "  $_" }

if ($LASTEXITCODE -eq 0) {
    Write-Host "`nBerhasil. Script terbaru sudah di GitHub." -ForegroundColor Green
    Write-Host "Jalankan di executor:" -ForegroundColor Gray
    Write-Host '  loadstring(game:HttpGet("https://raw.githubusercontent.com/ceguq/the_forge_v1/main/the_forge_v1.lua"))()' -ForegroundColor Gray
} else {
    Write-Host "`nPush gagal (kode $LASTEXITCODE)." -ForegroundColor Red
    Write-Host "Kredensial GitHub mungkin kedaluwarsa. Jalankan sekali:" -ForegroundColor Yellow
    Write-Host '  & "D:\Aplication\Git\ucrt64\bin\git-credential-manager.exe" github login' -ForegroundColor Gray
    exit 1
}
