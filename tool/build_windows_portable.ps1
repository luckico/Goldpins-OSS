# SPDX-License-Identifier: GPL-3.0-or-later
#
# Build a self-contained portable Windows x64 ZIP archive for Goldpins.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tool\build_windows_portable.ps1 [-SkipEngine] [-SkipSprites] [-SkipInstaller] [-Edition full|store]
#
# Output:
#   build\direct\Goldpins-<version>-windows-x64.zip
#   build\direct\Goldpins-<version>-windows-x64-setup.exe  (when Inno Setup 6 is installed and -SkipInstaller is not set)
#
# Portable mode:
#   By default, settings and recent files are stored in %APPDATA% so upgrading
#   to a new ZIP preserves user preferences. Creating an empty `portable.txt`
#   file (or a `user_data` folder) next to `goldpins.exe` switches storage to
#   `<exe_dir>\user_data`.

[CmdletBinding()]
param(
    [switch]$SkipEngine,
    [switch]$SkipSprites,
    [switch]$SkipInstaller,
    [ValidateSet('full', 'store')]
    [string]$Edition = 'full'
)

$ErrorActionPreference = 'Stop'

$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$AppDir = Join-Path $Root 'apps\goldpins'
$OutDir = Join-Path $Root 'build\direct'

function Find-DotNet {
    if ($env:DOTNET -and (Test-Path $env:DOTNET)) { return $env:DOTNET }
    $cmd = Get-Command dotnet -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $userDotnet = Join-Path $env:USERPROFILE '.dotnet\dotnet.exe'
    if (Test-Path $userDotnet) { return $userDotnet }
    throw 'dotnet not found. Install the .NET SDK listed in third_party/upstream.json.'
}

function Find-VcCrtDir {
    $vswhere = 'C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path $vswhere) {
        $installPaths = & $vswhere -all -products * -property installationPath
        foreach ($install in $installPaths) {
            $redistRoot = Join-Path $install 'VC\Redist\MSVC'
            if (-not (Test-Path $redistRoot)) { continue }
            $crtDirs = Get-ChildItem -Path $redistRoot -Directory -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending |
                ForEach-Object {
                    Get-ChildItem -Path (Join-Path $_.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' -ErrorAction SilentlyContinue
                }
            foreach ($dir in $crtDirs) {
                if ((Test-Path (Join-Path $dir.FullName 'msvcp140.dll')) -and
                    (Test-Path (Join-Path $dir.FullName 'vcruntime140.dll')) -and
                    (Test-Path (Join-Path $dir.FullName 'vcruntime140_1.dll'))) {
                    return $dir.FullName
                }
            }
        }
    }
    return 'C:\Windows\System32'
}

function Find-InnoSetup {
    $cmd = Get-Command iscc -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($candidate in @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
        'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
        'C:\Program Files\Inno Setup 6\ISCC.exe'
    )) {
        if (Test-Path $candidate) { return $candidate }
    }
    return $null
}

# Parse version: year.month.n+build from pubspec.yaml
$pubspec = Get-Content (Join-Path $AppDir 'pubspec.yaml')
$versionLine = ($pubspec | Where-Object { $_ -match '^version:\s*' } | Select-Object -First 1)
if (-not $versionLine) { throw 'Could not find version in apps/goldpins/pubspec.yaml' }
$rawVersion = ($versionLine -replace '^version:\s*', '').Trim()
$versionParts = $rawVersion.Split('+')
$versionName = $versionParts[0]
$buildNumber = if ($versionParts.Length -gt 1) { $versionParts[1] } else { '1' }
$fileVersion = $rawVersion.Replace('+', '-')

$dotnet = Find-DotNet

if (-not $SkipEngine) {
    Write-Host "== Building windows-x64 NativeAOT engine ($Edition edition) =="
    $engineStage = Join-Path $Root 'build\engine\windows-x64'
    if (Test-Path $engineStage) { Remove-Item -Recurse -Force $engineStage }
    & $dotnet publish (Join-Path $Root 'engine\Goldpins.Engine') `
        -c Release -r win-x64 `
        -p:PublishAot=true -p:NativeLib=Shared -p:StripSymbols=true -p:GoldpinsEdition=$Edition `
        -o $engineStage
    if ($LASTEXITCODE -ne 0) { throw "Engine NativeAOT publish failed with exit code $LASTEXITCODE" }

    $nativeOut = Join-Path $Root 'packages\goldpins_engine\native\windows-x64'
    New-Item -ItemType Directory -Force -Path $nativeOut | Out-Null
    Copy-Item -Force (Join-Path $engineStage 'goldpins_engine.dll') (Join-Path $nativeOut 'goldpins_engine.dll')
}

if (-not $SkipSprites) {
    Write-Host "== Exporting sprites ($Edition edition) =="
    & $dotnet run --project (Join-Path $Root 'engine\Goldpins.SpriteExport') -c Release -- `
        (Join-Path $Root 'third_party\PKHeX') `
        (Join-Path $AppDir 'assets\sprites') `
        (Join-Path $Root 'third_party\sprites.json') `
        $Edition
    if ($LASTEXITCODE -ne 0) { throw "Sprite export failed with exit code $LASTEXITCODE" }
}

Write-Host "== Building Windows Release app ($rawVersion, $Edition edition) =="
$buildArgs = @('build', 'windows', '--release')
if ($Edition -eq 'full') {
    $buildArgs += @(
        '--dart-define=GOLDPINS_DIRECT_UPDATE=true',
        "--dart-define=GOLDPINS_APP_VERSION=$versionName",
        "--dart-define=GOLDPINS_APP_BUILD=$buildNumber"
    )
}
Push-Location $AppDir
try {
    & flutter @buildArgs
    if ($LASTEXITCODE -ne 0) { throw "flutter build windows failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}

$releaseDir = Join-Path $AppDir 'build\windows\x64\runner\Release'
$bundleName = "Goldpins-$versionName-windows-x64"
$stageParent = Join-Path $OutDir 'staging'
$stageDir = Join-Path $stageParent $bundleName
$zipPath = Join-Path $OutDir "$bundleName.zip"

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
if (Test-Path $stageDir) { Remove-Item -Recurse -Force $stageDir }
if (Test-Path $zipPath) { Remove-Item -Force $zipPath }
New-Item -ItemType Directory -Force -Path $stageDir | Out-Null

Write-Host "== Staging portable bundle =="
Copy-Item -Recurse -Force (Join-Path $releaseDir '*') $stageDir

# Remove Android-only JNI helper DLL if pulled into the Windows runner output.
$unusedJni = Join-Path $stageDir 'dartjni.dll'
if (Test-Path $unusedJni) { Remove-Item -Force $unusedJni }

# Bundle app-local MSVC C++ runtime DLLs so fresh Windows 10/11 machines need no VC++ Redistributable.
$crtDir = Find-VcCrtDir
Write-Host "Using MSVC CRT DLLs from: $crtDir"
foreach ($dll in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
    $src = Join-Path $crtDir $dll
    if (-not (Test-Path $src)) { throw "Required CRT DLL not found: $src" }
    Copy-Item -Force $src (Join-Path $stageDir $dll)
}

# Include GPL-3.0-or-later license text in the distributed archive.
Copy-Item -Force (Join-Path $Root 'LICENSE') (Join-Path $stageDir 'LICENSE')

Write-Host "== Creating ZIP archive =="
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $stageDir,
    $zipPath,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $true
)

$py = Get-Command python -ErrorAction SilentlyContinue
if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
if ($py) {
    Write-Host "== Verifying edition ($Edition) =="
    & $py.Source (Join-Path $Root 'tool\verify_edition.py') $Edition $zipPath
    if ($LASTEXITCODE -ne 0) { throw "verify_edition.py failed with exit code $LASTEXITCODE" }
}

$setupPath = $null
if (-not $SkipInstaller) {
    $iscc = Find-InnoSetup
    if ($iscc) {
        Write-Host "== Building Inno Setup installer =="
        $setupBase = "Goldpins-$versionName-windows-x64-setup"
        $setupPath = Join-Path $OutDir "$setupBase.exe"
        if (Test-Path $setupPath) { Remove-Item -Force $setupPath }
        & $iscc `
            "/DAppVersion=$versionName" `
            "/DAppBuild=$buildNumber" `
            "/DSourceDir=$stageDir" `
            "/DOutputDir=$OutDir" `
            "/DOutputBase=$setupBase" `
            (Join-Path $PSScriptRoot 'goldpins.iss')
        if ($LASTEXITCODE -ne 0) { throw "Inno Setup compilation failed with exit code $LASTEXITCODE" }
    } else {
        Write-Warning 'Inno Setup 6 (ISCC.exe) not found; skipping installer build. Install with: winget install JRSoftware.InnoSetup'
    }
}

Remove-Item -Recurse -Force $stageParent

$zipInfo = Get-Item $zipPath
$sha256 = (Get-FileHash -Algorithm SHA256 $zipPath).Hash.ToLowerInvariant()
$sizeMb = [Math]::Round($zipInfo.Length / 1MB, 2)
Write-Host ""
Write-Host "Portable ZIP ready:"
Write-Host "  Path:   $zipPath"
Write-Host "  Size:   $sizeMb MB ($($zipInfo.Length) bytes)"
Write-Host "  SHA256: $sha256"

if ($setupPath -and (Test-Path $setupPath)) {
    $setupInfo = Get-Item $setupPath
    $setupSha = (Get-FileHash -Algorithm SHA256 $setupPath).Hash.ToLowerInvariant()
    $setupMb = [Math]::Round($setupInfo.Length / 1MB, 2)
    Write-Host ""
    Write-Host "Windows Installer ready:"
    Write-Host "  Path:   $setupPath"
    Write-Host "  Size:   $setupMb MB ($($setupInfo.Length) bytes)"
    Write-Host "  SHA256: $setupSha"
}
