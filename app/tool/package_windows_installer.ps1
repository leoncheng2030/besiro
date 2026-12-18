param(
    [switch]$SkipBuild,
    [string]$IsccPath = ""
)

$ErrorActionPreference = "Stop"
$appRoot = Split-Path -Parent $PSScriptRoot
$repoRoot = Split-Path -Parent $appRoot
$pubspec = Get-Content -LiteralPath (Join-Path $appRoot "pubspec.yaml") -Raw
if ($pubspec -notmatch "(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+([0-9]+))?") {
    throw "Unable to read the application version from pubspec.yaml."
}
$version = $Matches[1]
$build = if ($Matches[2]) { $Matches[2] } else { "0" }

$windowsSdk = $env:WINDOWS_FLUTTER_SDK
if (-not $windowsSdk) {
    throw "Set WINDOWS_FLUTTER_SDK to the official Flutter 3.50.1 SDK."
}
$flutter = Join-Path $windowsSdk "bin\flutter.bat"
if (-not (Test-Path -LiteralPath $flutter)) {
    throw "Windows Flutter SDK not found at $flutter."
}

if (-not $SkipBuild) {
    Push-Location $appRoot
    try {
        & $flutter pub get
        if ($LASTEXITCODE -ne 0) {
            throw "flutter pub get failed."
        }
        & $flutter build windows --release
        if ($LASTEXITCODE -ne 0) {
            throw "Flutter Windows release build failed."
        }
    }
    finally {
        Pop-Location
    }
}

& (Join-Path $PSScriptRoot "build_input_focus.ps1")
$releaseDir = Join-Path $appRoot "build\windows\x64\runner\Release"
$inputFocusDll = Join-Path $appRoot "build\input_focus\besiro_input_focus.dll"
if (-not (Test-Path -LiteralPath (Join-Path $releaseDir "besiro.exe"))) {
    throw "Windows release output was not found at $releaseDir."
}
Copy-Item -LiteralPath $inputFocusDll -Destination $releaseDir -Force

$candidates = @()
if ($IsccPath) {
    $candidates += $IsccPath
}
if ($env:INNO_SETUP_ISCC) {
    $candidates += $env:INNO_SETUP_ISCC
}
$localTools = Join-Path $repoRoot ".tools"
if (Test-Path -LiteralPath $localTools) {
    $candidates += Get-ChildItem -LiteralPath $localTools -Directory -Filter "inno-setup*" |
        Sort-Object Name -Descending |
        ForEach-Object { Join-Path $_.FullName "ISCC.exe" }
}
$candidates += @(
    "C:\Program Files\Inno Setup 7\ISCC.exe",
    "C:\Program Files (x86)\Inno Setup 7\ISCC.exe",
    "C:\Program Files\Inno Setup 6\ISCC.exe",
    "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
)
$iscc = $candidates |
    Where-Object { $_ -and (Test-Path -LiteralPath $_) } |
    Select-Object -First 1
if (-not $iscc) {
    throw "Inno Setup compiler not found. Install Inno Setup 7 or pass -IsccPath."
}

$distDir = Join-Path $appRoot "dist"
New-Item -ItemType Directory -Path $distDir -Force | Out-Null
$scriptPath = Join-Path $appRoot "packaging\Besiro.iss"
& $iscc "/DAppVersion=$version" "/DAppBuild=$build" $scriptPath
if ($LASTEXITCODE -ne 0) {
    throw "Inno Setup compilation failed."
}

$installerPath = Join-Path $distDir "Besiro-Setup-$version.exe"
if (-not (Test-Path -LiteralPath $installerPath)) {
    throw "Installer output was not created at $installerPath."
}
Get-Item -LiteralPath $installerPath |
    Select-Object FullName, Length, LastWriteTime
Get-FileHash -LiteralPath $installerPath -Algorithm SHA256 |
    Select-Object Path, Hash
