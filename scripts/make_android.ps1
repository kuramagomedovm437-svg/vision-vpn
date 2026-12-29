# Build Android apk: run from anywhere, script finds project root itself.
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$env:PATH = "D:\dev\tools\flutter\bin;D:\dev\tools\go\bin;$env:USERPROFILE\.cargo\bin;" + $env:PATH
$env:PUB_CACHE = "D:\dev\pubcache"
$env:ANDROID_HOME = "D:\dev\android-sdk"
$env:ANDROID_NDK_HOME = "D:\dev\android-sdk\ndk\28.2.13676358"

Set-Location $root

if (-not (Test-Path $env:ANDROID_NDK_HOME)) {
    Write-Host "NDK not found at $env:ANDROID_NDK_HOME" -ForegroundColor Red
    Write-Host "Installed NDK versions:"
    Get-ChildItem "D:\dev\android-sdk\ndk" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name
    Write-Host "Edit ANDROID_NDK_HOME in this script and ndkVersion in app\android\app\build.gradle.kts"
    exit 1
}

Write-Host "==> rust targets" -ForegroundColor Cyan
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
if (-not (Get-Command cargo-ndk -ErrorAction SilentlyContinue)) {
    Write-Host "==> installing cargo-ndk" -ForegroundColor Cyan
    cargo install cargo-ndk --locked
}

Write-Host "==> build (this takes a while)" -ForegroundColor Cyan
& (Join-Path $root "scripts\build_android.ps1")
if ($LASTEXITCODE -ne 0) { throw "build_android.ps1 failed (exit code $LASTEXITCODE)" }

$apk = Join-Path $root "app\build\app\outputs\flutter-apk\app-release.apk"
if (Test-Path $apk) {
    Write-Host ""
    Write-Host "DONE. APK:" -ForegroundColor Green
    Write-Host $apk
    Start-Process explorer.exe "/select,`"$apk`""
} else {
    Write-Host "APK not found - see errors above" -ForegroundColor Red
}
