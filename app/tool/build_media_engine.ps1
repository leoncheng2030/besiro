param(
    [string]$OutputDir = ""
)

$ErrorActionPreference = "Stop"

$appRoot = Split-Path $PSScriptRoot -Parent
$nativeRoot = Join-Path $appRoot "native\media_engine"
$buildRoot = if ($OutputDir) {
    $OutputDir
} else {
    Join-Path $appRoot "build\media_engine"
}
$vswhere = Join-Path ${env:ProgramFiles(x86)} `
    "Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path -LiteralPath $vswhere)) {
    throw "vswhere.exe was not found."
}

$visualStudio = & $vswhere -latest -products * `
    -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
    -property installationPath
if (-not $visualStudio) {
    throw "A Visual C++ build toolchain was not found."
}

$vcvars = Join-Path $visualStudio "VC\Auxiliary\build\vcvars64.bat"
New-Item -ItemType Directory -Path $buildRoot -Force | Out-Null
$objectRoot = Join-Path $buildRoot "obj"
New-Item -ItemType Directory -Path $objectRoot -Force | Out-Null
$common = "/nologo /std:c++20 /EHsc /O2 /W4 /DWIN32_LEAN_AND_MEAN " +
    "/DUNICODE /D_UNICODE /I`"$nativeRoot`""
$libraries = "d3d11.lib dxgi.lib mfplat.lib mfuuid.lib ole32.lib oleaut32.lib"

$dllCommand = "`"$vcvars`" >nul && cl.exe $common /LD " +
    "/Fo`"$objectRoot\besiro_media_engine.obj`" " +
    "/DBESIRO_MEDIA_ENGINE_EXPORTS `"$nativeRoot\besiro_media_engine.cpp`" " +
    "/link $libraries /OUT:`"$buildRoot\besiro_media_engine.dll`" " +
    "/IMPLIB:`"$buildRoot\besiro_media_engine.lib`""
& cmd.exe /d /s /c $dllCommand
if ($LASTEXITCODE -ne 0) {
    throw "Media engine DLL compilation failed."
}

$probeCommand = "`"$vcvars`" >nul && cl.exe $common " +
    "/Fo`"$objectRoot\besiro_media_probe.obj`" " +
    "`"$nativeRoot\besiro_media_probe.cpp`" " +
    "`"$buildRoot\besiro_media_engine.lib`" " +
    "/link $libraries /OUT:`"$buildRoot\besiro_media_probe.exe`""
& cmd.exe /d /s /c $probeCommand
if ($LASTEXITCODE -ne 0) {
    throw "Media engine probe compilation failed."
}

$testCommand = "`"$vcvars`" >nul && cl.exe $common " +
    "/Fo`"$objectRoot\besiro_media_engine_test.obj`" " +
    "`"$nativeRoot\besiro_media_engine_test.cpp`" " +
    "`"$buildRoot\besiro_media_engine.lib`" " +
    "/link $libraries /OUT:`"$buildRoot\besiro_media_engine_test.exe`""
& cmd.exe /d /s /c $testCommand
if ($LASTEXITCODE -ne 0) {
    throw "Media engine test compilation failed."
}

Get-ChildItem -LiteralPath $buildRoot -Filter "besiro_media_*" |
    Select-Object Name, Length, LastWriteTime
