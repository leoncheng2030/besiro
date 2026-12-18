$ErrorActionPreference = "Stop"

$appRoot = Split-Path $PSScriptRoot -Parent
$source = Join-Path $appRoot "native\input_focus\besiro_input_focus.cpp"
$output = Join-Path $appRoot "build\input_focus\besiro_input_focus.dll"
$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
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
$buildRoot = Split-Path $output
New-Item -ItemType Directory -Path $buildRoot -Force | Out-Null
$object = Join-Path $buildRoot "besiro_input_focus.obj"
$command = "`"$vcvars`" >nul && cl.exe /nologo /std:c++20 /EHsc /O2 " +
    "/DWIN32_LEAN_AND_MEAN /DUNICODE /D_UNICODE " +
    "/Fo`"$object`" `"$source`" " +
    "/link ole32.lib uiautomationcore.lib /DLL /OUT:`"$output`""
& cmd.exe /d /s /c $command
if ($LASTEXITCODE -ne 0) {
    throw "Input focus probe compilation failed."
}

Get-Item -LiteralPath $output | Select-Object FullName, Length, LastWriteTime
