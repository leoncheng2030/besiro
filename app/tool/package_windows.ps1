param(
    [string]$Version = "0.1.0"
)

$ErrorActionPreference = "Stop"
$appRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$windowsSdk = $env:WINDOWS_FLUTTER_SDK
if (-not $windowsSdk) {
    throw "Set WINDOWS_FLUTTER_SDK to the official Flutter 3.50.1 SDK."
}
$flutter = Join-Path $windowsSdk "bin\flutter.bat"
if (-not (Test-Path -LiteralPath $flutter)) {
    throw "Windows Flutter SDK not found at $flutter."
}
$releaseDir = Join-Path $appRoot "build\windows\x64\runner\Release"
$distDir = Join-Path $appRoot "dist"
$portableDir = Join-Path $distDir "Besiro-Windows-x64"
$stageDir = Join-Path $appRoot "build\windows_package"
$zipPath = Join-Path $distDir "Besiro-Windows-x64-$Version.zip"

Push-Location $appRoot
try {
    & $flutter build windows --release
    if ($LASTEXITCODE -ne 0) {
        throw "Flutter Windows build failed."
    }

    $inputFocusDll = Join-Path $appRoot "build\input_focus\besiro_input_focus.dll"
    if (Test-Path -LiteralPath $inputFocusDll) {
        Copy-Item -LiteralPath $inputFocusDll -Destination $releaseDir -Force
    }

    New-Item -ItemType Directory -Path $distDir -Force | Out-Null
    if (Test-Path -LiteralPath $stageDir) {
        remove-Item -LiteralPath $stageDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
    Copy-Item -Path (Join-Path $releaseDir "*") -Destination $stageDir -Recurse

    $toolsDir = Join-Path $stageDir "tools"
    New-Item -ItemType Directory -Path $toolsDir -Force | Out-Null
    $mftProbeExe = Join-Path $appRoot "build\mft_probe.exe"
    if (Test-Path -LiteralPath $mftProbeExe) {
        Copy-Item -LiteralPath $mftProbeExe -Destination $toolsDir
    }
    $dxgiProbeExe = Join-Path $appRoot "build\dxgi_capture_probe.exe"
    if (Test-Path -LiteralPath $dxgiProbeExe) {
        Copy-Item -LiteralPath $dxgiProbeExe -Destination $toolsDir
    }
    $nativeMediaDir = Join-Path $appRoot "build\media_engine"
    if (Test-Path -LiteralPath $nativeMediaDir) {
        Copy-Item -LiteralPath $nativeMediaDir `
            -Destination (Join-Path $toolsDir "native-media-engine") `
            -Recurse
    }
    Copy-Item -LiteralPath (Join-Path $appRoot "packaging\README-Windows.txt") -Destination $stageDir

    if (Test-Path -LiteralPath $zipPath) {
        remove-Item -LiteralPath $zipPath -Force
    }
    Compress-Archive -LiteralPath $stageDir -DestinationPath $zipPath
    try {
        if (Test-Path -LiteralPath $portableDir) {
            remove-Item -LiteralPath $portableDir -Recurse -Force
        }
        Copy-Item -LiteralPath $stageDir -Destination $portableDir -Recurse
    } catch {
        $portableDir = Join-Path (
            $distDir
        ) ("Besiro-Windows-x64-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
        Copy-Item -LiteralPath $stageDir -Destination $portableDir -Recurse
        Write-Warning "The active portable directory is in use; wrote $portableDir"
    }
    Get-FileHash -LiteralPath $zipPath -Algorithm SHA256 |
        Select-Object Path, Hash
}
finally {
    Pop-Location
}
