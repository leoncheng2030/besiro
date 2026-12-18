param(
    [ValidateRange(5, 60)]
    [int]$Seconds = 20,
    [int]$Display = 0
)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$form = [System.Windows.Forms.Form]::new()
$form.Text = 'Besiro Input Probe'
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$form.WindowState = [System.Windows.Forms.FormWindowState]::Maximized
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
$screens = [System.Windows.Forms.Screen]::AllScreens
$secondaryScreens = @($screens | Where-Object { -not $_.Primary })
$targetScreen = if ($Display -le 0) {
    [System.Windows.Forms.Screen]::PrimaryScreen
} elseif ($Display -le $secondaryScreens.Count) {
    $secondaryScreens[$Display - 1]
} else {
    [System.Windows.Forms.Screen]::PrimaryScreen
}
$form.bounds = $targetScreen.bounds
$form.TopMost = $true
$form.BackColor = [System.Drawing.Color]::black

$label = [System.Windows.Forms.Label]::new()
$label.Dock = [System.Windows.Forms.DockStyle]::Fill
$label.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$label.ForeColor = [System.Drawing.Color]::Lime
$label.BackColor = [System.Drawing.Color]::FromArgb(20, 20, 20)
$label.Font = [System.Drawing.Font]::new(
    'Consolas',
    72,
    [System.Drawing.FontStyle]::bold
)
$form.Controls.Add($label)

$frame = 0
$clicks = 0
$deadline = [DateTime]::UtcNow.AddSeconds($Seconds)
$timer = [System.Windows.Forms.Timer]::new()
$timer.Interval = 16
$timer.Add_Tick({
    $script:frame++
    $phase = $script:frame % 255
    $script:label.BackColor = [System.Drawing.Color]::FromArgb(
        $phase,
        255 - $phase,
        ($phase * 3) % 255
    )
    $script:label.Text = if ($script:clicks -gt 0) {
        "BESIRO CLICK RECEIVED`nCLICKS $($script:clicks)`nFRAME $($script:frame)"
    } else {
        "BESIRO MOTION PROBE`nFRAME $($script:frame)"
    }
    if ([DateTime]::UtcNow -ge $script:deadline) {
        $script:timer.Stop()
        $script:form.Close()
    }
})

$label.Add_Click({
    $script:clicks++
    $form.Text = "RC Motion Probe - CLICKS $($script:clicks)"
    [System.IO.File]::WriteAllText(
        (Join-Path $env:TEMP 'besiro_motion_click.txt'),
        "$($script:clicks) $([DateTime]::UtcNow.ToString('O'))"
    )
})

$form.Add_Shown({ $timer.Start() })
$form.Add_FormClosed({ $timer.Dispose() })
[System.Windows.Forms.Application]::run($form)
$form.Dispose()
