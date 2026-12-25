param(
    [switch]$SkipPubGet,
    [switch]$RunTests
)

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$FlutterDir = Join-Path $RepoRoot 'flutter'
$ToolchainRoot = 'D:\RustDesk\toolchain'
$OfficialInstall = 'D:\Gdesk\RustDesk'
$ReleaseDir = Join-Path $FlutterDir 'build\windows\x64\runner\Release'

$env:PATH = "$ToolchainRoot\flutter\bin;$ToolchainRoot\cargo\bin;$ToolchainRoot\llvm\bin;$env:PATH"
$env:PUB_CACHE = "$ToolchainRoot\pub-cache"

# Ensure librustdesk.dll is staged where CMakeLists.txt expects it
$TargetReleaseDir = Join-Path $RepoRoot 'target\release'
New-Item -ItemType Directory -Force -Path $TargetReleaseDir | Out-Null
$StagedDll = Join-Path $TargetReleaseDir 'librustdesk.dll'
if (-not (Test-Path $StagedDll)) {
    Copy-Item -Force (Join-Path $OfficialInstall 'librustdesk.dll') $StagedDll
}

# Verify bridge bindings exist
$BridgeDart = Join-Path $FlutterDir 'lib\generated_bridge.dart'
if (-not (Test-Path $BridgeDart)) {
    throw "Missing $BridgeDart. Run flutter_rust_bridge_codegen first."
}

Push-Location $FlutterDir
try {
    if (-not $SkipPubGet) {
        Write-Host '[LinkDesk] Running flutter pub get --enforce-lockfile...'
        flutter pub get --enforce-lockfile
        if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed ($LASTEXITCODE)" }
    }

    if ($RunTests) {
        Write-Host '[LinkDesk] Running LinkDesk unit and widget tests...'
        flutter test test/linkdesk/ test/smart_device_store_test.dart test/apple_ui_widgets_test.dart test/linkdesk_actions_test.dart test/desktop_thumbnail_store_test.dart test/waiting_for_image_dialog_test.dart test/quality_monitor_transport_test.dart
        if ($LASTEXITCODE -ne 0) { throw "flutter test failed ($LASTEXITCODE)" }
    }

    Write-Host '[LinkDesk] Building Windows x64 Release...'
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw "flutter build windows failed ($LASTEXITCODE)" }
} finally {
    Pop-Location
}

# Sync non-plugin companion runtime binaries from official 1.5.5 install (read-only source)
foreach ($item in @('dylib_virtual_display.dll', 'WindowInjection.dll', 'printer_driver_adapter.dll', 'RuntimeBroker_rustdesk.exe')) {
    $src = Join-Path $OfficialInstall $item
    if (Test-Path $src) {
        Copy-Item -Force $src (Join-Path $ReleaseDir $item)
    }
}
$UsbSrc = Join-Path $OfficialInstall 'usbmmidd_v2'
$UsbDst = Join-Path $ReleaseDir 'usbmmidd_v2'
if ((Test-Path $UsbSrc) -and (-not (Test-Path $UsbDst))) {
    Copy-Item -Recurse -Force $UsbSrc $UsbDst
}

Write-Host "[LinkDesk] Build complete: $(Join-Path $ReleaseDir 'rustdesk.exe')"
