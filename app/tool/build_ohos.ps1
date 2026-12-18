param(
    [ValidateSet("debug", "profile", "release")]
    [string]$Mode = "debug",
    [switch]$Install,
    [string]$DeviceId = ""
)

$ErrorActionPreference = "Stop"
$appRoot = Split-Path $PSScriptRoot -Parent
$sdk = $env:OHOS_FLUTTER_SDK
if (-not $sdk) {
    $sdk = (Get-Content (Join-Path $appRoot "ohos\local.properties") |
        Where-Object { $_ -match "^flutter\.sdk=" } |
        Select-Object -First 1)
    if (-not $sdk) {
        throw "Set OHOS_FLUTTER_SDK or flutter.sdk in ohos\local.properties."
    }
    $sdk = $sdk.Substring("flutter.sdk=".Length).replace("\\", "\")
}

$flutter = Join-Path $sdk "bin\flutter.bat"
$override = Join-Path $appRoot "pubspec_overrides.yaml"
$ohosOverride = Join-Path $appRoot "pubspec_overrides.ohos.yaml"
$localProperties = Join-Path $appRoot "ohos\local.properties"
if (Test-Path $override) {
    throw "pubspec_overrides.yaml already exists; preserve it before running the OHOS build."
}

$env:PATH = (($env:PATH -split ";" |
    Where-Object { $_ -and $_ -notlike "*WindowsApps*" }) -join ";")
$env:PUB_CACHE = if ($env:PUB_CACHE) {
    $env:PUB_CACHE
} else {
    Join-Path $env:LOCALAPPDATA "Pub\Cache"
}
if (-not $env:DEVECO_SDK_HOME) {
    $hwsdkLine = Get-Content $localProperties |
        Where-Object { $_ -match "^hwsdk\.dir=" } |
        Select-Object -First 1
    if (-not $hwsdkLine) {
        throw "Set DEVECO_SDK_HOME or hwsdk.dir in ohos\local.properties."
    }
    $env:DEVECO_SDK_HOME = $hwsdkLine.Substring(
        "hwsdk.dir=".Length
    ).replace("\\", "\")
}

$gitConfig = Join-Path $appRoot ".dart_tool\gitconfig"
New-Item -ItemType Directory -Force -Path (Split-Path $gitConfig) | Out-Null
[System.IO.File]::WriteAllText(
    $gitConfig,
    "[http]`n`tproxy =`n",
    [System.Text.UTF8Encoding]::new($false)
)
$env:GIT_CONFIG_GLOBAL = $gitConfig

Copy-Item -LiteralPath $ohosOverride -Destination $override
try {
    Push-Location $appRoot
    try {
        & $flutter pub get
        if ($LASTEXITCODE -ne 0) {
            throw "OHOS dependency resolution failed."
        }

        # The OHOS WebRTC beta builds the RTCStats report map but forgets to
        # append it to the returned array. Without this one-line compatibility
        # fix, every getStats() call is empty and telemetry shows zero FPS.
        $packageConfig = Get-Content -Raw (Join-Path $appRoot ".dart_tool\package_config.json") |
            ConvertFrom-Json
        $webrtcPackage = $packageConfig.packages |
            Where-Object { $_.name -eq "flutter_webrtc" } |
            Select-Object -First 1
        if (-not $webrtcPackage) {
            throw "flutter_webrtc package metadata is missing."
        }
        $webrtcRoot = ([Uri]$webrtcPackage.rootUri).LocalPath
        $statsUtils = Join-Path $webrtcRoot "ohos\src\main\ets\utils\RTCStatsUtils.ets"
        $statsAlreadyFixed =
            (Test-Path -LiteralPath $statsUtils) -and
            ([IO.File]::ReadAllText($statsUtils) -match "stats\.pushMap\(reportMap\)")
        $observer = Join-Path $webrtcRoot "ohos\src\main\ets\PeerConnectionObserver.ets"
        $observerText = if (Test-Path -LiteralPath $observer) {
            [IO.File]::ReadAllText($observer)
        } else {
            ""
        }
        if (-not $statsAlreadyFixed -and
            $observerText -notmatch "stats\.pushMap\(report_map\)") {
            $updatedObserver = $observerText.replace(
                "      report_map.set('values', v_map);",
                "      report_map.set('values', v_map);`n      stats.pushMap(report_map);"
            )
            if ($updatedObserver -eq $observerText) {
                throw "Could not patch OHOS WebRTC stats reporting."
            }
            [IO.File]::WriteAllText(
                $observer,
                $updatedObserver,
                [Text.UTF8Encoding]::new($false)
            )
        }

        # The OHOS beta can create the video surface before reporting frame
        # dimensions. Its RTCVideoView then falls back to a square viewport,
        # producing a black center box even though frames are decoding.
        $videoView = Join-Path $webrtcRoot "lib\src\native\rtc_video_view_impl.dart"
        $videoViewText = [IO.File]::ReadAllText($videoView)
        if ($videoViewText -notmatch "value\.width > 0 && value\.height > 0") {
            $updatedVideoView = $videoViewText.replace(
                "                  width: constraints.maxHeight * value.aspectRatio,",
                "                  width:`n" +
                    "                      constraints.maxHeight *`n" +
                    "                      ((value.width > 0 && value.height > 0)`n" +
                    "                          ? value.aspectRatio`n" +
                    "                          : 16 / 9),"
            )
            if ($updatedVideoView -eq $videoViewText) {
                throw "Could not patch OHOS video view aspect fallback."
            }
            [IO.File]::WriteAllText(
                $videoView,
                $updatedVideoView,
                [Text.UTF8Encoding]::new($false)
            )
        }

        # The OHOS plugin binds the remote stream before the platform view
        # has reported its surface id. The first srcObject assignment sends an
        # empty surfaceId, which the native side rejects, and updateRenderer
        # never re-binds the stream once putSurfaceId arrives. That leaves the
        # XComponent surface black even though frames decode. re-bind here.
        $videoViewText = [IO.File]::ReadAllText($videoView)
        if ($videoViewText -notmatch [regex]::Escape('_renderer.setSrcObject(stream: stream)')) {
            $rebindPattern = 'onRendererUpdated\?\.call\(id\);[\r\n]+\s*\}'
            $rebindReplacement = "onRendererUpdated?.call(id);`r`n" +
                "    final stream = _renderer.srcObject;`r`n" +
                "    if (stream != null) {`r`n" +
                "      _renderer.setSrcObject(stream: stream);`r`n" +
                "    }`r`n" +
                "  }"
            $updatedVideoView = [regex]::replace(
                $videoViewText,
                $rebindPattern,
                $rebindReplacement
            )
            if ($updatedVideoView -eq $videoViewText) {
                throw "Could not patch OHOS video surface rebind."
            }
            [IO.File]::WriteAllText(
                $videoView,
                $updatedVideoView,
                [Text.UTF8Encoding]::new($false)
            )
        }

        & $flutter build hap "--$Mode" --no-tree-shake-icons
        if ($LASTEXITCODE -ne 0) {
            throw "OHOS HAP build failed."
        }
        if ($Install) {
            $hdc = Join-Path $env:DEVECO_SDK_HOME "default\openharmony\toolchains\hdc.exe"
            $hap = Join-Path $appRoot "build\ohos\hap\entry-default-signed.hap"
            $installArgs = @("-t", $DeviceId, "install", "-r", $hap)
            if (-not $DeviceId) { $installArgs = @("install", "-r", $hap) }
            & $hdc @installArgs
            if ($LASTEXITCODE -ne 0) {
                throw "HAP installation failed."
            }
            $startArgs = @("-t", $DeviceId, "shell", "aa", "start", "-a", "EntryAbility", "-b", "com.besiro.remote")
            if (-not $DeviceId) {
                $startArgs = @("shell", "aa", "start", "-a", "EntryAbility", "-b", "com.besiro.remote")
            }
            & $hdc @startArgs
            if ($LASTEXITCODE -ne 0) {
                throw "The HAP installed, but the application did not start. Unlock the device and launch Besiro manually."
            }
        }
    } finally {
        Pop-Location
    }
} finally {
    remove-Item -LiteralPath $override -Force -ErrorAction SilentlyContinue
}
