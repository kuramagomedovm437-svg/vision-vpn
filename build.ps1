#Requires -Version 5.1
# Usage (run from the project root, e.g. C:\dev\vpn):
#   build-windows.bat           -> vpn_app.exe (Windows)
#   build-android.bat           -> app-release.apk (arm64 phones only, fast)
#   powershell -ExecutionPolicy Bypass -File .\build.ps1 android      -> APK for all ABIs
#   powershell -ExecutionPolicy Bypass -File .\build.ps1 all          -> exe + apk
param(
    [ValidateSet("windows", "android", "android-arm64", "all")]
    [string]$Target = "windows"
)

$ErrorActionPreference = "Stop"
$root = $PSScriptRoot

$env:PATH = "D:\dev\tools\flutter\bin;D:\dev\tools\go\bin;$env:USERPROFILE\.cargo\bin;" + $env:PATH
$env:PUB_CACHE = "D:\dev\pubcache"
$env:ANDROID_HOME = "D:\dev\android-sdk"
$env:ANDROID_NDK_HOME = "D:\dev\android-sdk\ndk\28.2.13676358"

$tags = "with_gvisor with_quic with_utls with_wireguard with_dhcp with_clash_api"

function Check([string]$what) {
    if ($LASTEXITCODE -ne 0) { throw "$what failed (exit code $LASTEXITCODE)" }
}

function Build-Windows {
    Set-Location $root
    Write-Host "==> [1/3] Rust: codegen + vpn_ffi.dll" -ForegroundColor Cyan
    flutter_rust_bridge_codegen generate
    Check "flutter_rust_bridge_codegen"
    cargo build -p vpn-ffi --release --features frb-generated
    Check "cargo build"

    Write-Host "==> [2/3] Flutter: windows release" -ForegroundColor Cyan
    Set-Location (Join-Path $root "app")
    flutter pub get
    Check "flutter pub get (turn on Developer Mode: start ms-settings:developers)"
    flutter build windows --release
    Check "flutter build windows"
    Set-Location $root

    $rel = Join-Path $root "app\build\windows\x64\runner\Release"
    Copy-Item (Join-Path $root "target\release\vpn_ffi.dll") $rel -Force

    Write-Host "==> [3/3] Go engine (vpnengine.exe)" -ForegroundColor Cyan
    Set-Location (Join-Path $root "engine")
    Remove-Item Env:GOOS, Env:GOARCH, Env:CC -ErrorAction SilentlyContinue
    $env:CGO_ENABLED = "0"
    go build -trimpath -ldflags "-s -w" -tags $tags -o (Join-Path $rel "vpnengine.exe") ./cmd/vpnengine
    Check "go build (windows)"
    Set-Location $root

    Write-Host ""
    Write-Host "DONE (Windows). Copy and run the whole folder (run as Administrator):" -ForegroundColor Green
    Write-Host "  $rel" -ForegroundColor Green
}

function Build-Android([bool]$arm64Only) {
    Set-Location $root
    Write-Host "==> Android: rust targets + cargo-ndk" -ForegroundColor Cyan
    rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
    Check "rustup target add"
    if (-not (Get-Command cargo-ndk -ErrorAction SilentlyContinue)) {
        cargo install cargo-ndk --locked
        Check "cargo install cargo-ndk"
    }

    $script = Join-Path $root "scripts\build_android.ps1"
    if ($arm64Only) { & $script -Arm64Only } else { & $script }

    $apk = Join-Path $root "app\build\app\outputs\flutter-apk\app-release.apk"
    if (-not (Test-Path $apk)) { throw "APK was not produced: $apk" }
    Write-Host ""
    Write-Host "DONE (Android). APK:" -ForegroundColor Green
    Write-Host "  $apk" -ForegroundColor Green
}

Start-Transcript -Path (Join-Path $root "build.log") -Force | Out-Null
$failed = $false
try {
    switch ($Target) {
        "windows"       { Build-Windows }
        "android"       { Build-Android $false }
        "android-arm64" { Build-Android $true }
        "all"           { Build-Windows; Build-Android $false }
    }
} catch {
    $failed = $true
    Write-Host ""
    Write-Host "BUILD FAILED: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Full log: $(Join-Path $root 'build.log')  (send this file)" -ForegroundColor Red
} finally {
    Stop-Transcript | Out-Null
}
if ($failed) { exit 1 }
