$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -Path @(
    $env:LENA_FADE_BRAND_CODE,
    (Join-Path $env:LENA_FADE_FOLDER_ASSETS 'FolderDropZone.cs'),
    (Join-Path $env:LENA_FADE_FOLDER_ASSETS 'LauncherRunner.cs')
) -ReferencedAssemblies System.dll,System.Windows.Forms.dll,System.Drawing.dll
[System.Windows.Forms.Application]::EnableVisualStyles()

$isCheck = ($env:LENA_MUSIC_CHECK -eq '1')
$script:defaultFadeDuration = 4.0
$script:minFadeDuration = 0.1
$script:fadeDuration = $script:defaultFadeDuration
$script:syncingDuration = $false

function Format-FadeDuration([double]$seconds) {
    $rounded = [Math]::Round($seconds, 2)
    return $rounded.ToString('0.##', [System.Globalization.CultureInfo]::InvariantCulture)
}

function Parse-FadeDuration([string]$text) {
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    $normalized = $text.Trim().Replace(',', '.')
    $parsed = 0.0
    if (-not [double]::TryParse($normalized, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsed)) {
        return $null
    }
    if ([double]::IsNaN($parsed) -or [double]::IsInfinity($parsed)) { return $null }
    return [Math]::Round($parsed, 2)
}

function Save-FadeDuration([double]$seconds) {
    if ([string]::IsNullOrWhiteSpace($env:LENA_FADE_DURATION_FILE)) { return }
    try {
        $dir = [IO.Path]::GetDirectoryName($env:LENA_FADE_DURATION_FILE)
        if (-not [string]::IsNullOrWhiteSpace($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
        [IO.File]::WriteAllText($env:LENA_FADE_DURATION_FILE, (Format-FadeDuration $seconds), (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

if (-not $isCheck -and -not [string]::IsNullOrWhiteSpace($env:LENA_FADE_DURATION)) {
    $initialDur = Parse-FadeDuration $env:LENA_FADE_DURATION
    if ($null -ne $initialDur -and $initialDur -ge $script:minFadeDuration) {
        $script:fadeDuration = $initialDur
    }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = if ($isCheck) { 'Проверка музыки' } else { 'S-кривая · ' + (Format-FadeDuration $script:fadeDuration) + ' сек' }
$form.ClientSize = if ($isCheck) { New-Object System.Drawing.Size(660,580) } else { New-Object System.Drawing.Size(660,585) }
$form.StartPosition = 'CenterScreen'
$form.AutoScroll = $true
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.MinimizeBox = $true
$form.ShowInTaskbar = $true
$form.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#15232d')
$form.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#edf5f5')
$form.Font = New-Object System.Drawing.Font('Segoe UI',10)
if (-not [string]::IsNullOrWhiteSpace($env:LENA_FADE_EXE) -and [IO.File]::Exists($env:LENA_FADE_EXE)) {
    try { $form.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($env:LENA_FADE_EXE) } catch {}
}

$toolTip = New-Object System.Windows.Forms.ToolTip
$toolTip.AutoPopDelay = 12000
$toolTip.InitialDelay = 400

function Apply-ButtonStyle($btn, $role) {
    if ($btn.Enabled) {
        switch ($role) {
            'primary' {
                $btn.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#63d7c1')
                $btn.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#0d2829')
                $btn.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml('#63d7c1')
            }
            'browse' {
                $btn.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#eaf0f0')
                $btn.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#17333d')
                $btn.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml('#b2c2c5')
            }
            default {
                $btn.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#304550')
                $btn.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#f0f6f7')
                $btn.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml('#52707b')
            }
        }
    } else {
        $btn.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#283f47')
        $btn.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#99b3b4')
        $btn.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml('#4d646c')
    }
}

function Set-ButtonTheme($btn, $role) {
    $btn.FlatStyle = 'Flat'
    $btn.FlatAppearance.BorderSize = 1
    $btn.UseVisualStyleBackColor = $false
    $btn.Tag = $role
    Apply-ButtonStyle $btn $role
    $btn.Add_EnabledChanged({ param($s, $e) Apply-ButtonStyle $s ([string]$s.Tag) })
}

$versionLabel = New-Object System.Windows.Forms.Label
$versionLabel.Text = 'v' + $env:LENA_FADE_VERSION
$versionLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#91a8aa')
$versionLabel.TextAlign = 'TopRight'
$versionLabel.SetBounds(540,6,92,18)
$form.Controls.Add($versionLabel)

$heading = New-Object System.Windows.Forms.Label
$heading.Text = if ($isCheck) { 'Проверка музыкальной библиотеки' } else { 'Плавное начало музыки' }
$heading.Font = New-Object System.Drawing.Font('Segoe UI', $(if ($isCheck) { 18 } else { 19 }), [System.Drawing.FontStyle]::Bold)
$heading.SetBounds(26,20,605,38)
$form.Controls.Add($heading)

$dropZone = [FolderDropZone]::new((Join-Path $env:LENA_FADE_FOLDER_ASSETS 'windows-folder.png'))
$dropZone.SetBounds(28,70,604,222)
$dropZone.ShowState('Перетащите папку сюда', $false, $false)
$form.Controls.Add($dropZone)

$logBox = New-Object System.Windows.Forms.TextBox
$logBox.Multiline = $true
$logBox.ReadOnly = $true
$logBox.ScrollBars = 'Vertical'
$logBox.WordWrap = $true
$logBox.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#10181d')
$logBox.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#d8e6e7')
$logBox.BorderStyle = 'FixedSingle'
$logBox.Font = New-Object System.Drawing.Font('Consolas',9.5)
$logBox.SetBounds(28,70,604,222)
$logBox.Visible = $false
$form.Controls.Add($logBox)

$updatePanel = New-Object System.Windows.Forms.Panel
$updatePanel.SetBounds(28,70,604,222)
$updatePanel.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#192d37')
$updatePanel.BorderStyle = 'FixedSingle'
$updatePanel.Visible = $false
$form.Controls.Add($updatePanel)

$updateCardTitle = New-Object System.Windows.Forms.Label
$updateCardTitle.Text = 'Обновление программы'
$updateCardTitle.Font = New-Object System.Drawing.Font('Segoe UI',13,[System.Drawing.FontStyle]::Bold)
$updateCardTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#edf5f5')
$updateCardTitle.TextAlign = 'MiddleCenter'
$updateCardTitle.SetBounds(20,16,564,28)
$updatePanel.Controls.Add($updateCardTitle)

$updateCardStage = New-Object System.Windows.Forms.Label
$updateCardStage.Text = 'Подготавливаем загрузку…'
$updateCardStage.Font = New-Object System.Drawing.Font('Segoe UI',10)
$updateCardStage.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#63d7c1')
$updateCardStage.TextAlign = 'MiddleCenter'
$updateCardStage.AutoEllipsis = $true
$updateCardStage.SetBounds(20,50,564,24)
$updatePanel.Controls.Add($updateCardStage)

$updateCardProgress = New-Object System.Windows.Forms.ProgressBar
$updateCardProgress.SetBounds(52,82,500,16)
$updateCardProgress.Minimum = 0
$updateCardProgress.Maximum = 100
$updateCardProgress.Style = 'Marquee'
$updatePanel.Controls.Add($updateCardProgress)

$updateCardWarn = New-Object System.Windows.Forms.Label
$updateCardWarn.Text = 'Не закрывайте окно и не отключайте интернет — после проверки программа перезапустится автоматически. При отмене или обрыве текущая версия останется рабочей.'
$updateCardWarn.Font = New-Object System.Drawing.Font('Segoe UI',8.8)
$updateCardWarn.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#2b2c22')
$updateCardWarn.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#f7d88b')
$updateCardWarn.BorderStyle = 'FixedSingle'
$updateCardWarn.TextAlign = 'MiddleCenter'
$updateCardWarn.SetBounds(36,110,532,52)
$updatePanel.Controls.Add($updateCardWarn)

$cancelUpdateButton = New-Object System.Windows.Forms.Button
$cancelUpdateButton.Text = 'Отменить обновление'
$cancelUpdateButton.SetBounds(212,174,180,32)
Set-ButtonTheme $cancelUpdateButton 'secondary'
$updatePanel.Controls.Add($cancelUpdateButton)

$folders = New-Object System.Windows.Forms.ComboBox
$folders.SetBounds(28,308,486,30)
$folders.DropDownStyle = 'DropDown'
$folders.MaxDropDownItems = 6
$folders.IntegralHeight = $false
$folders.DropDownHeight = 150
if (-not [string]::IsNullOrWhiteSpace($env:LENA_FADE_HISTORY_FILE) -and [IO.File]::Exists($env:LENA_FADE_HISTORY_FILE)) {
    foreach ($line in [IO.File]::ReadAllLines($env:LENA_FADE_HISTORY_FILE, [System.Text.Encoding]::UTF8)) {
        if (-not [string]::IsNullOrWhiteSpace($line)) {
            [void]$folders.Items.Add($line.Trim())
        }
    }
}
if (-not [string]::IsNullOrWhiteSpace($env:LENA_INITIAL_FOLDER)) {
    $folders.Text = $env:LENA_INITIAL_FOLDER.Trim()
} elseif ($folders.Items.Count -gt 0) {
    $folders.SelectedIndex = 0
} else {
    $folders.Text = [Environment]::GetFolderPath('MyMusic', 'DoNotVerify')
}
$form.Controls.Add($folders)

$browse = New-Object System.Windows.Forms.Button
$browse.Text = 'Обзор…'
$browse.SetBounds(526,306,106,32)
Set-ButtonTheme $browse 'browse'
$form.Controls.Add($browse)

$durationSlider = $null
$durationBox = $null
$resetDuration = $null
if (-not $isCheck) {
    $durationLabel = New-Object System.Windows.Forms.Label
    $durationLabel.Text = 'Длительность'
    $durationLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#edf5f5')
    $durationLabel.SetBounds(28,354,98,22)
    $form.Controls.Add($durationLabel)

    $durationSlider = New-Object System.Windows.Forms.TrackBar
    $durationSlider.Minimum = 1
    $durationSlider.Maximum = 20
    $durationSlider.SmallChange = 1
    $durationSlider.LargeChange = 2
    $durationSlider.TickStyle = 'None'
    $durationSlider.AutoSize = $false
    $durationSlider.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#15232d')
    $durationSlider.SetBounds(130,350,254,28)
    $form.Controls.Add($durationSlider)

    $durationBox = New-Object System.Windows.Forms.TextBox
    $durationBox.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#1e313d')
    $durationBox.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#edf5f5')
    $durationBox.BorderStyle = 'FixedSingle'
    $durationBox.TextAlign = 'Center'
    $durationBox.SetBounds(394,351,62,26)
    $toolTip.SetToolTip($durationBox, 'Можно ввести любое значение от 0.1 сек')
    $form.Controls.Add($durationBox)

    $durationUnit = New-Object System.Windows.Forms.Label
    $durationUnit.Text = 'сек'
    $durationUnit.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#91a8aa')
    $durationUnit.SetBounds(462,354,30,22)
    $form.Controls.Add($durationUnit)

    $resetDuration = New-Object System.Windows.Forms.Button
    $resetDuration.Text = 'По умолчанию'
    $resetDuration.SetBounds(500,348,132,30)
    Set-ButtonTheme $resetDuration 'secondary'
    $toolTip.SetToolTip($resetDuration, 'Сбросить на 4 сек (по умолчанию)')
    $form.Controls.Add($resetDuration)
}

$note = New-Object System.Windows.Forms.Label
$note.Text = if ($isCheck) { 'Отчёт и история проверок — в подпапке «Проверка музыки».' } else { 'Только треки этой папки. Результаты — в «S-кривая ' + (Format-FadeDuration $script:fadeDuration) + ' сек».' }
$note.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#b5cacc')
$note.SetBounds(28,$(if ($isCheck) { 346 } else { 386 }),604,22)
$form.Controls.Add($note)

$recursive = New-Object System.Windows.Forms.CheckBox
$journalButton = New-Object System.Windows.Forms.Button
if ($isCheck) {
    $recursive.Text = 'Включая подпапки'
    $recursive.Checked = ($env:LENA_INITIAL_RECURSIVE -ne '0')
    $recursive.SetBounds(28,373,260,26)
    $form.Controls.Add($recursive)

    $journalButton.Text = 'Открыть журнал'
    $journalButton.SetBounds(490,370,142,30)
    $journalButton.Enabled = (-not [string]::IsNullOrWhiteSpace($env:LENA_CHECK_LOG) -and [IO.File]::Exists($env:LENA_CHECK_LOG))
    Set-ButtonTheme $journalButton 'secondary'
    $toolTip.SetToolTip($journalButton, 'Журнал последней проверки сохраняется на этом компьютере.')
    $journalButton.Add_Click({
        if (-not [string]::IsNullOrWhiteSpace($env:LENA_CHECK_LOG) -and [IO.File]::Exists($env:LENA_CHECK_LOG)) {
            try { [void][System.Diagnostics.Process]::Start($env:LENA_CHECK_LOG) } catch {}
        }
    })
    $form.Controls.Add($journalButton)
}

$statusY = if ($isCheck) { 406 } else { 414 }
$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Text = ''
$statusLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#edf5f5')
$statusLabel.AutoEllipsis = $true
$statusLabel.SetBounds(28,$statusY,604,24)
$form.Controls.Add($statusLabel)

$progressBar = New-Object System.Windows.Forms.ProgressBar
$progressBar.SetBounds(28,($statusY + 28),604,12)
$progressBar.Minimum = 0
$progressBar.Maximum = 100
$progressBar.Visible = $false
$form.Controls.Add($progressBar)

$updateY = if ($isCheck) { 456 } else { 464 }
$updateLabel = New-Object System.Windows.Forms.Label
$updateLabel.Text = 'Проверяем обновления…'
$updateLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#91a8aa')
$updateLabel.AutoEllipsis = $true
$updateLabel.SetBounds(28,($updateY + 5),486,24)
$form.Controls.Add($updateLabel)

$updateButton = New-Object System.Windows.Forms.Button
$updateButton.Text = 'Обновить'
$updateButton.SetBounds(526,$updateY,106,32)
$updateButton.Visible = $false
$updateButton.Enabled = $false
Set-ButtonTheme $updateButton 'secondary'
$form.Controls.Add($updateButton)

$brandY = if ($isCheck) { 502 } else { 508 }
$brand = [IGBrandControl]::new($env:LENA_FADE_BRAND_IMAGE)
$brand.SetBounds(28,$brandY,112,62)
$form.Controls.Add($brand)

$btnY = $brandY + 16
$anotherFolder = New-Object System.Windows.Forms.Button
$anotherFolder.Text = 'Другая папка'
$anotherFolder.SetBounds(148,$btnY,136,34)
$anotherFolder.Visible = $false
Set-ButtonTheme $anotherFolder 'secondary'
$form.Controls.Add($anotherFolder)

$resultButton = New-Object System.Windows.Forms.Button
$resultButton.Text = if ($isCheck) { 'Открыть отчёт' } else { 'Результаты' }
$resultButton.SetBounds(288,$btnY,$(if ($isCheck) { 126 } else { 104 }),34)
$resultButton.Enabled = $false
Set-ButtonTheme $resultButton 'secondary'
$form.Controls.Add($resultButton)

$stopButton = New-Object System.Windows.Forms.Button
$stopButton.Text = 'Остановить'
$stopButton.SetBounds($(if ($isCheck) { 418 } else { 396 }),$btnY,$(if ($isCheck) { 108 } else { 110 }),34)
$stopButton.Enabled = $false
Set-ButtonTheme $stopButton 'secondary'
$form.Controls.Add($stopButton)

$start = New-Object System.Windows.Forms.Button
$start.Text = if ($isCheck) { 'Проверить' } else { 'Обработать' }
$start.SetBounds($(if ($isCheck) { 530 } else { 510 }),$btnY,$(if ($isCheck) { 102 } else { 122 }),34)
Set-ButtonTheme $start 'primary'
$form.Controls.Add($start)
$form.AcceptButton = $start

$script:runner = [LauncherRunner]::new()
$script:busy = $false
$script:updating = $false
$script:wasShowingLog = $false
$script:updateAvailable = $false
$script:latestVersion = ''
$script:updateNotes = ''
$script:closeAfterStop = $false
$script:stopRequested = $false
$script:reportPath = $null
$script:outputPath = $null

function Update-FolderZone {
    if ($folders.Text -and $folders.Text -eq $dropZone.Tag) {
        $dropZone.ShowState('Папка выбрана', $false, $true)
    } else {
        $dropZone.ShowState('Перетащите папку сюда', $false, $false)
    }
}

function Set-SelectedFolder($path) {
    if ($script:busy) { return }
    $dropZone.Visible = $true
    $logBox.Visible = $false
    $anotherFolder.Visible = $false
    $dropZone.Tag = $path
    $folders.Text = $path
    $statusLabel.Text = if ($isCheck) { 'Папка выбрана. Нажмите «Проверить».' } else { 'Папка выбрана. Нажмите «Обработать».' }
    $toolTip.SetToolTip($statusLabel, $statusLabel.Text)
    Update-FolderZone
}

function Remember-FolderItem($path) {
    $items = New-Object System.Collections.Generic.List[string]
    $items.Add($path)
    foreach ($item in $folders.Items) {
        $s = [string]$item
        if (-not [string]::IsNullOrWhiteSpace($s) -and -not $s.Equals($path, [StringComparison]::OrdinalIgnoreCase)) {
            $items.Add($s)
        }
        if ($items.Count -ge 6) { break }
    }
    $folders.Items.Clear()
    foreach ($item in $items) { [void]$folders.Items.Add($item) }
    $folders.Text = $path
}

function Update-DurationUI([bool]$syncText) {
    if ($isCheck) { return }
    $script:syncingDuration = $true
    try {
        $formatted = Format-FadeDuration $script:fadeDuration
        $sliderVal = [Math]::Round($script:fadeDuration * 2.0)
        if ($sliderVal -lt $durationSlider.Minimum) { $sliderVal = $durationSlider.Minimum }
        if ($sliderVal -gt $durationSlider.Maximum) { $sliderVal = $durationSlider.Maximum }
        $durationSlider.Value = $sliderVal
        if ($syncText) { $durationBox.Text = $formatted }
        $form.Text = 'S-кривая · ' + $formatted + ' сек'
        $note.Text = 'Только треки этой папки. Результаты — в «S-кривая ' + $formatted + ' сек».'
        $resetDuration.Enabled = (-not $script:busy) -and ([Math]::Abs($script:fadeDuration - $script:defaultFadeDuration) -gt 0.001)
    } finally {
        $script:syncingDuration = $false
    }
}

function Commit-DurationBox([bool]$reportError) {
    if ($isCheck) { return $true }
    $parsed = Parse-FadeDuration $durationBox.Text
    if ($null -eq $parsed -or $parsed -lt $script:minFadeDuration) {
        if ($reportError) {
            $statusLabel.Text = 'Длительность должна быть не меньше ' + (Format-FadeDuration $script:minFadeDuration) + ' сек.'
            $toolTip.SetToolTip($statusLabel, $statusLabel.Text)
        }
        Update-DurationUI $true
        return $false
    }
    $script:fadeDuration = $parsed
    Update-DurationUI $true
    Save-FadeDuration $script:fadeDuration
    return $true
}

if (-not $isCheck) {
    $durationSlider.Add_ValueChanged({
        if ($script:syncingDuration -or $script:busy) { return }
        $script:fadeDuration = [Math]::Round($durationSlider.Value / 2.0, 2)
        Update-DurationUI $true
        Save-FadeDuration $script:fadeDuration
    })
    $durationBox.Add_TextChanged({
        if ($script:syncingDuration -or $script:busy) { return }
        $parsed = Parse-FadeDuration $durationBox.Text
        if ($null -ne $parsed -and $parsed -ge $script:minFadeDuration) {
            $script:fadeDuration = $parsed
            Update-DurationUI $false
            Save-FadeDuration $script:fadeDuration
        }
    })
    $durationBox.Add_Leave({
        if (-not $script:busy) { [void](Commit-DurationBox $true) }
    })
    $resetDuration.Add_Click({
        if ($script:busy) { return }
        $script:fadeDuration = $script:defaultFadeDuration
        Update-DurationUI $true
        Save-FadeDuration $script:fadeDuration
    })
    Update-DurationUI $true
}

function Set-BusyState([bool]$value) {
    $script:busy = $value
    $folders.Enabled = -not $value
    $browse.Enabled = -not $value
    if ($isCheck) {
        $recursive.Enabled = -not $value
    } else {
        $durationSlider.Enabled = -not $value
        $durationBox.Enabled = -not $value
        $resetDuration.Enabled = (-not $value) -and ([Math]::Abs($script:fadeDuration - $script:defaultFadeDuration) -gt 0.001)
    }
    $anotherFolder.Enabled = -not $value
    $start.Enabled = (-not $value) -and (-not [string]::IsNullOrWhiteSpace($folders.Text))
    $stopButton.Enabled = $value
    $updateButton.Enabled = (-not $value) -and $script:updateAvailable
    if ($isCheck) {
        $resultButton.Enabled = (-not $value) -and (-not [string]::IsNullOrWhiteSpace($script:reportPath)) -and [IO.File]::Exists($script:reportPath)
    } else {
        $resultButton.Enabled = (-not $value) -and (-not [string]::IsNullOrWhiteSpace($script:outputPath)) -and [IO.Directory]::Exists($script:outputPath)
    }
    if ($value) {
        $progressBar.Visible = $true
        $progressBar.Style = 'Marquee'
        $progressBar.MarqueeAnimationSpeed = 25
        $progressBar.Value = 0
    } else {
        $progressBar.Visible = $false
        $progressBar.MarqueeAnimationSpeed = 0
    }
}

$browse.Add_Click({
    if ($script:busy) { return }
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = if ($isCheck) { 'Выберите папку с музыкой' } else { 'Выберите папку с исходными аудиофайлами' }
    $probe = $folders.Text.Trim()
    while (-not [string]::IsNullOrWhiteSpace($probe) -and -not [IO.Directory]::Exists($probe)) {
        $parent = [IO.Path]::GetDirectoryName($probe)
        if ($parent -eq $probe) { $probe = ''; break }
        $probe = $parent
    }
    if (-not [string]::IsNullOrWhiteSpace($probe)) { $dialog.SelectedPath = $probe }
    if ($dialog.ShowDialog($form) -eq 'OK') { Set-SelectedFolder $dialog.SelectedPath }
    $dialog.Dispose()
})

$anotherFolder.Add_Click({
    if ($script:busy) { return }
    $dropZone.Visible = $true
    $logBox.Visible = $false
    $anotherFolder.Visible = $false
    $statusLabel.Text = ''
    $toolTip.SetToolTip($statusLabel, '')
    Update-FolderZone
})

$resultButton.Add_Click({
    if ($isCheck) {
        if (-not [string]::IsNullOrWhiteSpace($script:reportPath) -and [IO.File]::Exists($script:reportPath)) {
            try { [void][System.Diagnostics.Process]::Start($script:reportPath) } catch {}
        }
    } else {
        if (-not [string]::IsNullOrWhiteSpace($script:outputPath) -and [IO.Directory]::Exists($script:outputPath)) {
            try { [void][System.Diagnostics.Process]::Start('explorer.exe', $script:outputPath) } catch {}
        }
    }
})

function Show-UpdateCard([string]$stage, [bool]$canCancel) {
    if (-not $updatePanel.Visible) {
        $script:wasShowingLog = $logBox.Visible
    }
    $dropZone.Visible = $false
    $logBox.Visible = $false
    $anotherFolder.Visible = $false
    $updatePanel.Visible = $true
    $updateCardTitle.Text = if ([string]::IsNullOrWhiteSpace($script:latestVersion)) { 'Обновление программы' } else { 'Обновление до версии ' + $script:latestVersion }
    $updateCardStage.Text = $stage
    $updateCardProgress.Style = 'Marquee'
    $updateCardProgress.MarqueeAnimationSpeed = 25
    $updateCardProgress.Value = 0
    $cancelUpdateButton.Enabled = $canCancel
}

function Hide-UpdateCard {
    $updateCardProgress.MarqueeAnimationSpeed = 0
    $updatePanel.Visible = $false
    $logBox.Visible = $script:wasShowingLog
    $dropZone.Visible = -not $script:wasShowingLog
    $anotherFolder.Visible = $script:wasShowingLog
}

$cancelUpdateButton.Add_Click({
    if (-not $script:busy -or -not $script:updating) { return }
    $cancelUpdateButton.Enabled = $false
    $stopButton.Enabled = $false
    $script:stopRequested = $true
    $updateCardStage.Text = 'Отменяем загрузку и очищаем временные файлы…'
    $statusLabel.Text = 'Отменяем загрузку обновления…'
    $toolTip.SetToolTip($statusLabel, $statusLabel.Text)
    $script:runner.RequestStop()
})

$stopButton.Add_Click({
    if (-not $script:busy) { return }
    $stopButton.Enabled = $false
    if ($script:updating) {
        $cancelUpdateButton.Enabled = $false
        $updateCardStage.Text = 'Отменяем загрузку и очищаем временные файлы…'
    }
    $script:stopRequested = $true
    $statusLabel.Text = if ($script:updating) { 'Отменяем загрузку обновления…' } elseif ($isCheck) { 'Останавливаем проверку и сохраняем готовые результаты…' } else { 'Останавливаем задачу…' }
    $toolTip.SetToolTip($statusLabel, $statusLabel.Text)
    $script:runner.RequestStop()
})

$start.Add_Click({
    if ($script:busy) { return }
    if (-not $isCheck -and -not (Commit-DurationBox $true)) { return }
    $selected = $folders.Text.Trim()
    if (-not [IO.Directory]::Exists($selected)) {
        [void][System.Windows.Forms.MessageBox]::Show($form,'Выберите существующую папку.','Папка не найдена')
        return
    }
    try {
        $selected = [IO.Path]::GetFullPath($selected)
        Remember-FolderItem $selected
        $dropZone.Tag = $selected
        $dropZone.Visible = $false
        $logBox.Clear()
        $logBox.Visible = $true
        $anotherFolder.Visible = $true
        $script:stopRequested = $false
        if ($isCheck) {
            $script:reportPath = $null
            $cliArgs = @('--folder', $selected, ('--recursive=' + ([string]$recursive.Checked).ToLowerInvariant()), '--remember')
            $statusLabel.Text = 'Готовим проверку музыки…'
            $logTarget = $env:LENA_CHECK_LOG
        } else {
            $script:outputPath = $null
            $cliArgs = @('--folder', $selected, '--duration', (Format-FadeDuration $script:fadeDuration))
            $statusLabel.Text = 'Обработка… Исходные треки остаются на месте.'
            $logTarget = $null
        }
        $toolTip.SetToolTip($statusLabel, $statusLabel.Text)
        $script:runner.Start($env:LENA_FADE_EXE, [string[]]$cliArgs, $logTarget, $isCheck, 'work')
        Set-BusyState $true
        if ($isCheck -and -not [string]::IsNullOrWhiteSpace($env:LENA_CHECK_LOG) -and [IO.File]::Exists($env:LENA_CHECK_LOG)) {
            $journalButton.Enabled = $true
        }
        $workTimer.Start()
    } catch {
        Set-BusyState $false
        [void][System.Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Не удалось запустить')
    }
})

$updateButton.Add_Click({
    if ($script:busy) { return }
    $titleText = if ([string]::IsNullOrWhiteSpace($script:latestVersion)) { 'Установить обновление?' } else { 'Обновить S-кривую до версии ' + $script:latestVersion + '?' }
    $bodyText = 'Программа скачает новую версию, проверит её и автоматически перезапустится. Во время обновления нельзя обрабатывать музыку.'
    if (-not [string]::IsNullOrWhiteSpace($script:updateNotes)) {
        $bodyText = $script:updateNotes + "`r`n`r`n" + $bodyText
    }
    $confirm = [System.Windows.Forms.MessageBox]::Show($form, ($titleText + "`r`n`r`n" + $bodyText), 'Обновление программы', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    try {
        $script:stopRequested = $false
        $script:updating = $true
        Show-UpdateCard 'Подключаемся к серверу обновлений…' $true
        $statusLabel.Text = 'Загружаем и проверяем обновление…'
        $toolTip.SetToolTip($statusLabel, $statusLabel.Text)
        $script:runner.Start($env:LENA_FADE_EXE, [string[]]@('--install-update'), $null, $false, 'update')
        Set-BusyState $true
        $progressBar.Visible = $false
        $workTimer.Start()
    } catch {
        $script:updating = $false
        Hide-UpdateCard
        Set-BusyState $false
        $statusLabel.Text = 'Не удалось запустить установку обновления.'
    }
})

$workTimer = New-Object System.Windows.Forms.Timer
$workTimer.Interval = 120
$workTimer.Add_Tick({
    $snap = $script:runner.TakeSnapshot()
    if (-not [string]::IsNullOrEmpty($snap.AddedLog)) {
        $logBox.AppendText($snap.AddedLog)
        if ($logBox.TextLength -gt 262144) {
            $logBox.Text = $logBox.Text.Substring($logBox.TextLength - 262144)
        }
        $logBox.SelectionStart = $logBox.TextLength
        $logBox.ScrollToCaret()
    }
    if (-not [string]::IsNullOrEmpty($snap.StatusMessage) -and -not $script:stopRequested -and -not $script:closeAfterStop) {
        $statusLabel.Text = $snap.StatusMessage
        $toolTip.SetToolTip($statusLabel, $snap.StatusMessage)
        if ($script:updating) {
            $updateCardStage.Text = if ($snap.HasProgressPercent -and -not $snap.StatusMessage.Contains('%')) { '{0} ({1}%)' -f $snap.StatusMessage, $snap.ProgressPercent } else { $snap.StatusMessage }
        }
    }
    if ($snap.HasProgressPercent) {
        $clamped = [Math]::Max(0, [Math]::Min(100, $snap.ProgressPercent))
        if ($script:updating) {
            $updateCardProgress.Style = 'Continuous'
            $updateCardProgress.MarqueeAnimationSpeed = 0
            $updateCardProgress.Value = $clamped
        } elseif ($progressBar.Visible) {
            $progressBar.Style = 'Continuous'
            $progressBar.MarqueeAnimationSpeed = 0
            $progressBar.Value = $clamped
        }
    }
    if (-not $snap.Finished) { return }

    $workTimer.Stop()
    if ($snap.Mode -eq 'work') {
        $res = $null
        if (-not [string]::IsNullOrWhiteSpace($snap.ResultJson)) {
            try { $res = $snap.ResultJson | ConvertFrom-Json } catch {}
        }
        if ($isCheck) {
            if ($null -ne $res) {
                if (-not [string]::IsNullOrWhiteSpace($res.output)) { $script:reportPath = $res.output }
                if (-not [string]::IsNullOrWhiteSpace($res.error)) {
                    $logBox.AppendText("`r`n" + $res.error + "`r`n")
                }
                if ($res.report_interrupted) {
                    $statusLabel.Text = 'Результаты проверки сохранены. Подготовка фрагментов остановлена; откройте отчёт.'
                } elseif ($res.interrupted -and [string]::IsNullOrWhiteSpace($res.output)) {
                    $statusLabel.Text = 'Проверка остановлена. Можно запустить её снова.'
                } elseif ($res.interrupted) {
                    $statusLabel.Text = ('Остановлено. Проверено: {0} из {1}. Готовые результаты сохранены.' -f $res.checked, $res.total)
                } elseif ($res.error -and ($res.error -match 'permission denied|Access is denied|Отказано в доступе')) {
                    $statusLabel.Text = 'Нет доступа к папке. Нажмите «Обзор…» и выберите её заново.'
                } elseif ($res.error -and ($res.error -match 'в выбранной папке нет аудиофайлов')) {
                    $statusLabel.Text = 'В этой папке не найдено музыки. Выберите другую папку или включите «Включая подпапки».'
                } elseif (-not [string]::IsNullOrWhiteSpace($res.error)) {
                    $statusLabel.Text = 'Не удалось закончить проверку. Причина — в журнале.'
                } else {
                    $msg = 'Проверено: {0}. Требует внимания: {1}. Стоит прослушать: {2}.' -f $res.checked, $res.errors, $res.warnings
                    if ($res.incomplete -gt 0) { $msg += (' Не проверено до конца: {0}.' -f $res.incomplete) }
                    $statusLabel.Text = $msg
                    if (($res.errors -gt 0 -or $res.warnings -gt 0 -or $res.incomplete -gt 0) -and -not [string]::IsNullOrWhiteSpace($script:reportPath) -and [IO.File]::Exists($script:reportPath)) {
                        try { [void][System.Diagnostics.Process]::Start($script:reportPath) } catch {}
                    }
                }
            } else {
                $statusLabel.Text = 'Проверка прервалась. Подробности сохранены в журнале ниже.'
            }
            if ($snap.LogWriteFailed) { $statusLabel.Text += ' Журнал не сохранён.' }
            if (-not [string]::IsNullOrWhiteSpace($env:LENA_CHECK_LOG) -and [IO.File]::Exists($env:LENA_CHECK_LOG)) {
                $journalButton.Enabled = $true
            }
        } else {
            if ($null -ne $res) {
                if (-not [string]::IsNullOrWhiteSpace($res.output)) { $script:outputPath = $res.output }
                if ($snap.ExitCode -eq 2) {
                    $statusLabel.Text = ('Остановлено. Готово: {0}. Ошибок: {1}.' -f $res.done, $res.failed)
                } elseif (-not [string]::IsNullOrWhiteSpace($res.error)) {
                    $statusLabel.Text = $res.error
                } else {
                    $statusLabel.Text = ('Готово: {0}. Ошибок: {1}.' -f $res.done, $res.failed)
                }
            } else {
                $statusLabel.Text = ('Обработка завершилась с кодом {0}. Подробности — в журнале.' -f $snap.ExitCode)
            }
        }
    } elseif ($snap.Mode -eq 'update') {
        $res = $null
        if (-not [string]::IsNullOrWhiteSpace($snap.ResultJson)) {
            try { $res = $snap.ResultJson | ConvertFrom-Json } catch {}
        }
        if ($null -ne $res -and -not [string]::IsNullOrWhiteSpace($res.target) -and [string]::IsNullOrWhiteSpace($res.error)) {
            $cancelUpdateButton.Enabled = $false
            $updateCardStage.Text = 'Перезапускаем программу…'
            $updateCardProgress.Style = 'Continuous'
            $updateCardProgress.Value = 100
            $payload = @{
                action = 'launch_update'
                target = [string]$res.target
                folder = $folders.Text.Trim()
                recursive = [bool]$recursive.Checked
            } | ConvertTo-Json -Compress
            [IO.File]::WriteAllText($env:LENA_FADE_SELECTION, $payload, (New-Object System.Text.UTF8Encoding($false)))
            $script:updating = $false
            Set-BusyState $false
            $form.DialogResult = 'OK'
            $form.Close()
            return
        }
        $script:updating = $false
        Hide-UpdateCard
        if ($snap.ExitCode -eq 2) {
            $statusLabel.Text = 'Загрузка отменена. Текущая версия сохранена.'
        } elseif ($null -ne $res -and -not [string]::IsNullOrWhiteSpace($res.error)) {
            $statusLabel.Text = 'Обновление не установлено: ' + $res.error
        } else {
            $statusLabel.Text = 'Не удалось установить обновление. Текущая версия сохранена.'
        }
    }
    $toolTip.SetToolTip($statusLabel, $statusLabel.Text)
    Set-BusyState $false
    if ($script:closeAfterStop) {
        $form.Close()
    }
})

$updateTimer = New-Object System.Windows.Forms.Timer
$updateTimer.Interval = 250
$script:nextUpdateResult = 0
$updateTimer.Add_Tick({
    $path = '{0}-{1}.json' -f $env:LENA_FADE_UPDATE_STATUS, $script:nextUpdateResult
    if (-not [IO.File]::Exists($path)) { return }
    try { $status = [IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json } catch { return }
    $script:nextUpdateResult++
    try { [IO.File]::Delete($path) } catch {}
    $updateTimer.Interval = 2000
    if ($status.error -and $updateButton.Visible) { return }
    $script:updateAvailable = [bool]$status.available
    $updateButton.Visible = $script:updateAvailable
    $updateButton.Enabled = $script:updateAvailable -and (-not $script:busy)
    if ($script:updateAvailable) {
        $script:latestVersion = [string]$status.latest
        $script:updateNotes = ([string]$status.notes).Trim()
        $updateLabel.Text = 'Доступна версия ' + $status.latest
        $updateLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#efbd4b')
        $toolTip.SetToolTip($updateLabel, $status.notes)
    } else {
        $updateLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#91a8aa')
        if ($status.error) {
            $updateLabel.Text = 'Проверка обновлений недоступна. Можно работать.'
            $toolTip.SetToolTip($updateLabel, $status.error)
        } else {
            $updateLabel.Text = 'Установлена актуальная версия ' + $status.current
            $toolTip.SetToolTip($updateLabel, '')
        }
    }
})
$updateTimer.Start()

$form.Add_FormClosing({
    param($sender, $e)
    if ($script:runner.IsRunning) {
        if (-not [string]::IsNullOrWhiteSpace($env:CI) -or $script:closeAfterStop) {
            $script:runner.ForceKill()
            return
        }
        if ($script:updating) {
            $confirmClose = [System.Windows.Forms.MessageBox]::Show($form, "Идёт обновление. Отменить загрузку и выйти?`r`nТекущая версия останется рабочей, а недокачанные файлы будут удалены.", 'Отменить обновление?', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
            if ($confirmClose -ne [System.Windows.Forms.DialogResult]::Yes) {
                $e.Cancel = $true
                return
            }
            $cancelUpdateButton.Enabled = $false
            $updateCardStage.Text = 'Отменяем загрузку и очищаем временные файлы…'
        }
        $e.Cancel = $true
        $script:closeAfterStop = $true
        $script:stopRequested = $true
        $stopButton.Enabled = $false
        $statusLabel.Text = if ($script:updating) { 'Отменяем обновление и закрываем окно…' } else { 'Останавливаем задачу и закрываем окно…' }
        $toolTip.SetToolTip($statusLabel, $statusLabel.Text)
        $script:runner.RequestStop()
    }
})
$form.Add_FormClosed({
    $workTimer.Stop(); $workTimer.Dispose()
    $updateTimer.Stop(); $updateTimer.Dispose()
    $toolTip.Dispose()
})

$folders.Add_TextChanged({
    if (-not $script:busy) {
        $start.Enabled = -not [string]::IsNullOrWhiteSpace($folders.Text)
    }
    Update-FolderZone
})
$folders.Add_SelectionChangeCommitted({ Set-SelectedFolder ([string]$folders.SelectedItem) })
$start.Enabled = -not [string]::IsNullOrWhiteSpace($folders.Text)
# A remembered or redirected music folder can be offline. Validate on Start.
if ($start.Enabled) {
    $dropZone.Tag = $folders.Text
    Update-FolderZone
}

function Get-DroppedFolder($data) {
    try {
        if ($null -eq $data -or -not $data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) { return $null }
        $paths = @($data.GetData([System.Windows.Forms.DataFormats]::FileDrop))
        if ($paths.Count -ne 1 -or -not [IO.Directory]::Exists([string]$paths[0])) { return $null }
        return [IO.Path]::GetFullPath([string]$paths[0])
    } catch { return $null }
}
$dragOver = {
    param($sender, $eventArgs)
    $eventArgs.Effect = [System.Windows.Forms.DragDropEffects]::None
    if (-not $script:busy -and (Get-DroppedFolder $eventArgs.Data) -and (($eventArgs.AllowedEffect -band [System.Windows.Forms.DragDropEffects]::Copy) -ne 0)) {
        $eventArgs.Effect = [System.Windows.Forms.DragDropEffects]::Copy
        $dropZone.ShowState('Отпустите, чтобы выбрать', $true, $false)
    } else { Update-FolderZone }
}
$dropFolder = {
    param($sender, $eventArgs)
    if ($script:busy) { return }
    $path = Get-DroppedFolder $eventArgs.Data
    if ($path -and (($eventArgs.AllowedEffect -band [System.Windows.Forms.DragDropEffects]::Copy) -ne 0)) {
        Set-SelectedFolder $path
    } else { Update-FolderZone }
}
foreach ($control in (@($form) + @($form.Controls))) {
    $control.AllowDrop = $true
    $control.Add_DragEnter($dragOver)
    $control.Add_DragOver($dragOver)
    $control.Add_DragLeave({ Update-FolderZone })
    $control.Add_DragDrop($dropFolder)
}

$form.Add_Shown({
    $form.Activate()
    $folders.SelectionLength = 0
    if ($start.Enabled) { $form.ActiveControl = $start } else { $form.ActiveControl = $browse }
    [IO.File]::WriteAllText($env:LENA_FADE_READY,'ready')
})
$workArea = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
if ($form.Height -gt $workArea.Height) { $form.Height = $workArea.Height }
[void]$form.ShowDialog()
$form.Dispose()
