param(
    [switch]$BuildFirst,
    [switch]$SwitchService,
    [switch]$SyncUiOnly,
    [switch]$RevertToOriginal,
    [string]$InstallDir = "D:\LinkDesk",
    [string]$OriginalDir = "D:\Gdesk\RustDesk",
    [switch]$ElevatedWorker,
    [string]$LogFile = ""
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$ReleaseDir = Join-Path $RepoRoot "flutter\build\windows\x64\runner\Release"

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($id)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Write-DeployLog([string]$msg) {
    $line = "[LinkDesk Deploy] $msg"
    Write-Output $line
    if ($LogFile) {
        Add-Content -Path $LogFile -Value $line -Encoding UTF8
    }
}

function Set-Shortcut {
    param(
        [string]$ShortcutPath,
        [string]$TargetPath,
        [string]$Arguments = "",
        [string]$WorkingDirectory = "",
        [string]$Description = ""
    )
    $parent = Split-Path -Parent $ShortcutPath
    if (-not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $shell = New-Object -ComObject WScript.Shell
    $sc = $shell.CreateShortcut($ShortcutPath)
    $sc.TargetPath = $TargetPath
    $sc.Arguments = $Arguments
    $sc.WorkingDirectory = if ($WorkingDirectory) { $WorkingDirectory } else { Split-Path -Parent $TargetPath }
    $sc.IconLocation = "$TargetPath,0"
    if ($Description) { $sc.Description = $Description }
    $sc.Save()
}

function Stop-AllRustDeskProcesses {
    Write-DeployLog "Stopping RustDesk service and running UI/tray processes..."
    $svc = Get-Service -Name "RustDesk" -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne "Stopped") {
        Stop-Service -Name "RustDesk" -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
    }
    Get-Process -Name "RustDesk","rustdesk" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 700
}

function Sync-ReleaseToInstallDir {
    if (-not (Test-Path (Join-Path $ReleaseDir "rustdesk.exe"))) {
        throw "Release binary not found at $ReleaseDir\rustdesk.exe. Run build_linkdesk_win.ps1 first."
    }
    if (-not (Test-Path $InstallDir)) {
        New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    }

    Write-DeployLog "Syncing Release build from $ReleaseDir to $InstallDir..."
    Get-ChildItem -Path $ReleaseDir | ForEach-Object {
        if ($_.Name -ieq "rustdesk.exe") {
            Copy-Item -Path $_.FullName -Destination (Join-Path $InstallDir "RustDesk.exe") -Force
        } elseif ($_.PSIsContainer) {
            $dstDir = Join-Path $InstallDir $_.Name
            if (Test-Path $dstDir) {
                Remove-Item -Path $dstDir -Recurse -Force
            }
            Copy-Item -Path $_.FullName -Destination $dstDir -Recurse -Force
        } else {
            Copy-Item -Path $_.FullName -Destination (Join-Path $InstallDir $_.Name) -Force
        }
    }

    # Copy printer drivers & meta.toml from original install if present (keep original untouched)
    foreach ($extra in @("drivers", "usbmmidd_v2", "meta.toml")) {
        $src = Join-Path $OriginalDir $extra
        $dst = Join-Path $InstallDir $extra
        if ((Test-Path $src) -and -not (Test-Path $dst)) {
            Copy-Item -Path $src -Destination $dst -Recurse -Force
        }
    }
}

function Configure-ServiceAndShortcuts([string]$TargetDir, [bool]$IsLinkDesk) {
    $targetExe = Join-Path $TargetDir "RustDesk.exe"
    if (-not (Test-Path $targetExe)) {
        throw "Target executable missing: $targetExe"
    }

    $scBinPath = '\"{0}\" --service' -f $targetExe
    $svc = Get-Service -Name "RustDesk" -ErrorAction SilentlyContinue
    if ($svc) {
        Write-DeployLog "Reconfiguring Windows service 'RustDesk' -> $scBinPath"
        $scProc = Start-Process -FilePath "sc.exe" -ArgumentList ('config RustDesk binPath= "{0}" start= auto' -f $scBinPath) -Wait -NoNewWindow -PassThru
        if ($scProc.ExitCode -ne 0) {
            throw "sc.exe config RustDesk failed with exit code $($scProc.ExitCode)"
        }
    } else {
        Write-DeployLog "Creating Windows service 'RustDesk' -> $scBinPath"
        $scProc = Start-Process -FilePath "sc.exe" -ArgumentList ('create RustDesk binPath= "{0}" start= auto DisplayName= "RustDesk Service"' -f $scBinPath) -Wait -NoNewWindow -PassThru
        if ($scProc.ExitCode -ne 0) {
            throw "sc.exe create RustDesk failed with exit code $($scProc.ExitCode)"
        }
    }

    # Update Startup Tray & Start Menu shortcuts so tray + shortcuts always launch the unified binary
    $startupTray = "C:\ProgramData\Microsoft\Windows\Start Menu\Programs\Startup\RustDesk Tray.lnk"
    $startMenu = "C:\ProgramData\Microsoft\Windows\Start Menu\Programs\RustDesk\RustDesk.lnk"
    $publicDesktop = "C:\Users\Public\Desktop\RustDesk.lnk"

    Set-Shortcut -ShortcutPath $startupTray -TargetPath $targetExe -Arguments "--tray" -WorkingDirectory $TargetDir -Description "Gdesk Tray"
    Set-Shortcut -ShortcutPath $startMenu -TargetPath $targetExe -WorkingDirectory $TargetDir -Description "Gdesk Remote Desktop"
    if (Test-Path $publicDesktop) {
        Set-Shortcut -ShortcutPath $publicDesktop -TargetPath $targetExe -WorkingDirectory $TargetDir -Description "Gdesk Remote Desktop"
    }

    # Keep HKLM Uninstall\RustDesk InstallLocation aligned so Rust core's
    # is_cur_exe_the_installed() recognizes the active unified binary (auto-tray, service checks).
    $uninstKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\RustDesk"
    if (Test-Path $uninstKey) {
        Write-DeployLog "Updating InstallLocation registry key -> $TargetDir"
        Set-ItemProperty -Path $uninstKey -Name "InstallLocation" -Value $TargetDir
        Set-ItemProperty -Path $uninstKey -Name "DisplayIcon" -Value $targetExe
    }

    Write-DeployLog "Starting RustDesk service..."
    Start-Service -Name "RustDesk"
    Start-Sleep -Seconds 2
    $svcAfter = Get-Service -Name "RustDesk"
    Write-DeployLog "Service status: $($svcAfter.Status)"
}

if ($BuildFirst -and -not $ElevatedWorker) {
    Write-DeployLog "Running build_linkdesk_win.ps1 -SkipPubGet -RunTests..."
    & powershell -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "build_linkdesk_win.ps1") -SkipPubGet -RunTests
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

if ($RevertToOriginal) {
    if (-not (Test-IsAdmin)) {
        $logPath = Join-Path $env:TEMP "linkdesk_deploy_worker.log"
        if (Test-Path $logPath) { Remove-Item $logPath -Force }
        $argsList = @(
            "-NoProfile", "-ExecutionPolicy", "Bypass",
            "-File", "`"$PSCommandPath`"",
            "-RevertToOriginal", "-ElevatedWorker",
            "-InstallDir", "`"$InstallDir`"",
            "-OriginalDir", "`"$OriginalDir`"",
            "-LogFile", "`"$logPath`""
        )
        Write-DeployLog "Requesting Administrator confirmation (UAC) to revert service to $OriginalDir..."
        $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $argsList -Verb RunAs -Wait -PassThru
        if (Test-Path $logPath) { Get-Content $logPath }
        if ($proc.ExitCode -ne 0) { exit $proc.ExitCode }
        $userDesktopLinkDesk = Join-Path ([Environment]::GetFolderPath("Desktop")) "LinkDesk.lnk"
        if (Test-Path $userDesktopLinkDesk) {
            Remove-Item -Path $userDesktopLinkDesk -Force -ErrorAction SilentlyContinue
        }
        Start-Process -FilePath (Join-Path $OriginalDir "RustDesk.exe") -ArgumentList "--tray" -WorkingDirectory $OriginalDir | Out-Null
        Write-DeployLog "Reverted cleanly to $OriginalDir."
        exit 0
    }

    try {
        Stop-AllRustDeskProcesses
        Configure-ServiceAndShortcuts -TargetDir $OriginalDir -IsLinkDesk $false
        exit 0
    } catch {
        Write-DeployLog "ERROR: $($_.Exception.Message)"
        exit 1
    }
}

if ($SwitchService) {
    if (-not (Test-IsAdmin)) {
        $logPath = Join-Path $env:TEMP "linkdesk_deploy_worker.log"
        if (Test-Path $logPath) { Remove-Item $logPath -Force }
        $argsList = @(
            "-NoProfile", "-ExecutionPolicy", "Bypass",
            "-File", "`"$PSCommandPath`"",
            "-SwitchService", "-ElevatedWorker",
            "-InstallDir", "`"$InstallDir`"",
            "-OriginalDir", "`"$OriginalDir`"",
            "-LogFile", "`"$logPath`""
        )
        Write-DeployLog "Requesting Administrator confirmation (UAC) to deploy unified service at $InstallDir..."
        $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $argsList -Verb RunAs -Wait -PassThru
        if (Test-Path $logPath) { Get-Content $logPath }
        if ($proc.ExitCode -ne 0) { exit $proc.ExitCode }

        # Create per-user Desktop shortcut in the interactive user's profile
        $installedExe = Join-Path $InstallDir "RustDesk.exe"
        $userDesktopGdesk = Join-Path ([Environment]::GetFolderPath("Desktop")) "Gdesk.lnk"
        Set-Shortcut -ShortcutPath $userDesktopGdesk -TargetPath $installedExe -WorkingDirectory $InstallDir -Description "Gdesk Remote Desktop"
        $oldDesktopLinkDesk = Join-Path ([Environment]::GetFolderPath("Desktop")) "LinkDesk.lnk"
        if (Test-Path $oldDesktopLinkDesk) {
            Remove-Item -Path $oldDesktopLinkDesk -Force -ErrorAction SilentlyContinue
        }

        # Launch user-session tray + main LinkDesk window as current user (not elevated!)
        Start-Sleep -Milliseconds 800
        $hasTray = Get-CimInstance Win32_Process -Filter "Name = 'RustDesk.exe'" | Where-Object { $_.CommandLine -like "*--tray*" }
        if (-not $hasTray) {
            Start-Process -FilePath $installedExe -ArgumentList "--tray" -WorkingDirectory $InstallDir | Out-Null
            Start-Sleep -Milliseconds 600
        }
        Start-Process -FilePath $installedExe -WorkingDirectory $InstallDir | Out-Null
        Write-DeployLog "Unified LinkDesk deployed & started from $installedExe"
        exit 0
    }

    try {
        Stop-AllRustDeskProcesses
        Sync-ReleaseToInstallDir
        Configure-ServiceAndShortcuts -TargetDir $InstallDir -IsLinkDesk $true
        exit 0
    } catch {
        Write-DeployLog "ERROR: $($_.Exception.Message)"
        exit 1
    }
}

if ($SyncUiOnly) {
    $srcData = Join-Path $ReleaseDir "data"
    $dstData = Join-Path $InstallDir "data"
    if (-not (Test-Path (Join-Path $srcData "app.so"))) {
        throw "Release Flutter payload missing at $srcData\app.so. Run build_linkdesk_win.ps1 first."
    }
    Write-DeployLog "Fast UI sync: stopping non-service LinkDesk UI windows..."
    Get-CimInstance Win32_Process -Filter "Name = 'RustDesk.exe'" | Where-Object {
        $_.CommandLine -notlike "*--service*" -and $_.CommandLine -notlike "*--server*"
    } | ForEach-Object {
        Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 600
    if (Test-Path $dstData) {
        Remove-Item -Path $dstData -Recurse -Force
    }
    Copy-Item -Path $srcData -Destination $dstData -Recurse -Force
    Write-DeployLog "Synced Flutter UI data/ to $dstData (Windows service untouched)."
    $installedExe = Join-Path $InstallDir "RustDesk.exe"
    Start-Process -FilePath $installedExe -ArgumentList "--tray" -WorkingDirectory $InstallDir | Out-Null
    Start-Sleep -Milliseconds 500
    Start-Process -FilePath $installedExe -WorkingDirectory $InstallDir | Out-Null
    Write-DeployLog "Relaunched LinkDesk tray + window from $installedExe."
    exit 0
}

# Default (non-elevated file-only staging if -SwitchService is omitted)
Sync-ReleaseToInstallDir
Write-DeployLog "Staged files to $InstallDir. Pass -SwitchService to take over the Windows service & tray, or -SyncUiOnly for fast Dart UI updates."
