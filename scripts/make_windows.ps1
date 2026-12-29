# Build Windows exe: run from anywhere, script finds project root itself.
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$env:PATH = "C:\dev\tools\flutter\bin;C:\dev\tools\go\bin;$env:USERPROFILE\.cargo\bin;" + $env:PATH
$env:PUB_CACHE = "C:\dev\pubcache"

function Step($name, [scriptblock]$block) {
    Write-Host ""
    Write-Host "==> $name" -ForegroundColor Cyan
    & $block
    if ($LASTEXITCODE -ne 0) { throw "FAILED: $name (exit code $LASTEXITCODE)" }
}

Set-Location $root

Step "1/5 flutter_rust_bridge codegen" { flutter_rust_bridge_codegen generate }
Step "2/5 cargo build (vpn_ffi.dll)"   { cargo build -p vpn-ffi --release --features frb-generated }

Step "3/5 flutter build windows" {
    Push-Location (Join-Path $root "app")
    try { flutter pub get; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; flutter build windows --release }
    finally { Pop-Location }
}

$rel = Join-Path $root "app\build\windows\x64\runner\Release"
Step "4/5 copy vpn_ffi.dll" {
    Copy-Item (Join-Path $root "target\release\vpn_ffi.dll") $rel -Force
    $global:LASTEXITCODE = 0
}

Step "5/5 go build vpnengine.exe" {
    Push-Location (Join-Path $root "engine")
    try {
        $env:CGO_ENABLED = "0"
        go build -trimpath -ldflags "-s -w" -tags "with_gvisor with_quic with_utls with_wireguard with_dhcp with_clash_api" -o (Join-Path $rel "vpnengine.exe") ./cmd/vpnengine
    }
    finally { Pop-Location }
}

Write-Host ""
Write-Host "DONE. Folder with the program:" -ForegroundColor Green
Write-Host $rel
Start-Process explorer.exe $rel
