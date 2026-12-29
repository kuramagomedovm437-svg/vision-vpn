#Requires -Version 5.1
param([switch]$Arm64Only)
$ErrorActionPreference = "Stop"

function Check([string]$what) {
    if ($LASTEXITCODE -ne 0) { throw "$what failed (exit code $LASTEXITCODE)" }
}

$root = Split-Path -Parent $PSScriptRoot
$jniLibs = Join-Path $root "app\android\app\src\main\jniLibs"

if (-not $env:ANDROID_NDK_HOME) {
    $env:ANDROID_NDK_HOME = "D:\dev\android-sdk\ndk\28.2.13676358"
}
if (-not $env:ANDROID_HOME) {
    $env:ANDROID_HOME = "D:\dev\android-sdk"
}
$ndkBin = Join-Path $env:ANDROID_NDK_HOME "toolchains\llvm\prebuilt\windows-x86_64\bin"

Push-Location $root
try {
    Write-Host "==> FRB codegen"
    flutter_rust_bridge_codegen generate
    Check "flutter_rust_bridge_codegen"

    Write-Host "==> cargo ndk (Rust cdylib per ABI)"
    if ($Arm64Only) {
        $ndkTargets = @("-t", "arm64-v8a")
    } else {
        $ndkTargets = @("-t", "arm64-v8a", "-t", "armeabi-v7a", "-t", "x86_64")
    }
    cargo ndk @ndkTargets --platform 26 `
        -o $jniLibs build -p vpn-ffi --release --features frb-generated
    Check "cargo ndk"

    Write-Host "==> engine (Go c-shared per ABI)"
    $abis = @(
        @{ Abi = "arm64-v8a";   GoArch = "arm64"; Cc = "aarch64-linux-android26-clang.cmd" },
        @{ Abi = "armeabi-v7a"; GoArch = "arm";   Cc = "armv7a-linux-androideabi26-clang.cmd" },
        @{ Abi = "x86_64";      GoArch = "amd64"; Cc = "x86_64-linux-android26-clang.cmd" }
    )
    if ($Arm64Only) { $abis = @($abis | Where-Object { $_.Abi -eq "arm64-v8a" }) }
    $tags = "with_gvisor with_quic with_utls with_wireguard with_dhcp with_clash_api"

    Push-Location (Join-Path $root "engine")
    try {
        go mod tidy
        Check "go mod tidy"
        $env:GOOS = "android"
        $env:CGO_ENABLED = "1"
        foreach ($target in $abis) {
            $outDir = Join-Path $jniLibs $target.Abi
            New-Item -ItemType Directory -Force -Path $outDir | Out-Null
            $env:GOARCH = $target.GoArch
            $env:CC = Join-Path $ndkBin $target.Cc
            go build -trimpath -ldflags "-s -w" -tags $tags `
                -buildmode=c-shared -o (Join-Path $outDir "libvpnengine.so") ./shim
            Check "go build ($($target.Abi))"
        }
    } finally {
        Remove-Item Env:GOOS, Env:GOARCH, Env:CC -ErrorAction SilentlyContinue
        Pop-Location
    }

    Write-Host "==> flutter apk"
    Push-Location (Join-Path $root "app")
    try {
        flutter pub get
        Check "flutter pub get"
        flutter build apk --release
        Check "flutter build apk"
    } finally { Pop-Location }
} finally {
    Pop-Location
}
