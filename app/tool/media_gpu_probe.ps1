param(
    [string]$Engine = "",
    [int]$Seconds = 10
)

$ErrorActionPreference = "Stop"
$appRoot = Split-Path $PSScriptRoot -Parent
if (-not $Engine) {
    $Engine = Join-Path $appRoot "build\media_engine\besiro_media_probe.exe"
}
$log = Join-Path $appRoot "build\media_gpu_probe.log"
$motion = Start-Process -FilePath "powershell.exe" -ArgumentList @(
    "-NoProfile",
    "-ExecutionPolicy",
    "Bypass",
    "-File",
    (Join-Path $PSScriptRoot "motion_probe.ps1"),
    "-Seconds",
    ([string]($Seconds + 5))
) -WindowStyle Hidden -PassThru

Start-Sleep -Seconds 1
$probe = Start-Process -FilePath $Engine -ArgumentList @(
    [string]$Seconds,
    "0",
    "1280",
    "720",
    "4000",
    "-"
) -RedirectStandardOutput $log -PassThru

Start-Sleep -Seconds 3
$samples = (Get-Counter "\GPU Engine(*)\Utilization Percentage" `
    -SampleInterval 1 -MaxSamples 3 -ErrorAction SilentlyContinue).CounterSamples
$processSamples = $samples |
    Where-Object { $_.InstanceName -like "pid_$($probe.Id)_*" } |
    Sort-Object CookedValue -Descending |
    Select-Object -First 20 InstanceName,CookedValue
$processSamples | Format-Table -AutoSize

Wait-Process -Id $probe.Id -Timeout ($Seconds + 10)
Get-Content $log
