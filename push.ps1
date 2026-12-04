# ============================================================
# push.ps1 - Commit & push the_forge_v1.lua ke GitHub
# ------------------------------------------------------------
# Cara pakai (dari folder SCRIPT_V4.2):
#   .\push.ps1
#   .\push.ps1 -Message "tambah fitur raid"
#
# Pertama kali akan muncul dialog login GitHub di browser.
# Setelah itu kredensial tersimpan dan push berjalan otomatis.
# ============================================================
param(
    [string]$Message = ""
)

$ErrorActionPreference = "Stop"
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

Write-Host "`nPush ke GitHub..." -ForegroundColor Cyan
# GCM_INTERACTIVE memungkinkan login browser saat pertama kali.
git push origin main

if ($LASTEXITCODE -eq 0) {
    Write-Host "`nBerhasil. Script terbaru sudah di GitHub." -ForegroundColor Green
    Write-Host "Jalankan di executor:" -ForegroundColor Gray
    Write-Host '  loadstring(game:HttpGet("https://raw.githubusercontent.com/ceguq/the_forge_v1/main/the_forge_v1.lua"))()' -ForegroundColor Gray
} else {
    Write-Host "`nPush gagal (kode $LASTEXITCODE)." -ForegroundColor Red
    Write-Host "Kalau muncul pesan login, selesaikan di browser lalu jalankan ulang." -ForegroundColor Yellow
}
