#Requires -Version 5.1
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$release = Join-Path $root "app\build\windows\x64\runner\Release"

function Invoke-Step($name, $block) {
    Write-Host "==> $name"
    & $block
}

Push-Location $root
try {
    Invoke-Step "flutter_rust_bridge codegen" { flutter_rust_bridge_codegen generate }

    Invoke-Step "cargo build (cdylib)" {
        cargo build -p vpn-ffi --release --features frb-generated
    }

    Invoke-Step "stage DLLs" {
        New-Item -ItemType Directory -Force -Path $release | Out-Null
        Copy-Item (Join-Path $root "target\release\vpn_ffi.dll") $release -Force
    }

    Invoke-Step "engine (Go standalone, no C toolchain)" {
        Push-Location (Join-Path $root "engine")
        try {
            if (-not (Get-Command go -ErrorAction SilentlyContinue)) {
                Write-Warning "Go not installed; skipping engine build"
            } else {
                go mod tidy
                $tags = "with_gvisor with_quic with_utls with_wireguard with_dhcp with_clash_api"
                go build -trimpath -ldflags "-s -w" -tags $tags `
                    -o (Join-Path $release "vpnengine.exe") ./cmd/vpnengine
            }
        } finally {
            Pop-Location
        }
    }

    Invoke-Step "flutter windows" {
        Push-Location (Join-Path $root "app")
        try { flutter build windows --release } finally { Pop-Location }
    }
} finally {
    Pop-Location
}

Write-Host "Done. Ship $release (vision.exe + vpn_ffi.dll + vpnengine.exe + data/)."
Write-Host "wintun.dll is embedded in the Go engine and extracted at runtime."
