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
$form = New-Object System.Windows.Forms.Form
$form.Text = if ($isCheck) { 'Проверка музыки' } else { 'S-кривая · 4 сек' }
$form.ClientSize = if ($isCheck) { New-Object System.Drawing.Size(660,580) } else { New-Object System.Drawing.Size(660,545) }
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
    $folders.Text = [Environment]::GetFolderPath('MyMusic')
}
$form.Controls.Add($folders)

$browse = New-Object System.Windows.Forms.Button
$browse.Text = 'Обзор…'
$browse.SetBounds(526,306,106,32)
Set-ButtonTheme $browse 'browse'
$form.Controls.Add($browse)

$note = New-Object System.Windows.Forms.Label
$note.Text = if ($isCheck) { 'Отчёт и история проверок — в подпапке «Проверка музыки».' } else { 'Только треки этой папки. Результаты — в «S-кривая 4 сек».' }
$note.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#b5cacc')
$note.SetBounds(28,346,604,22)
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

$statusY = if ($isCheck) { 406 } else { 374 }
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

$updateY = if ($isCheck) { 456 } else { 424 }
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

$brandY = if ($isCheck) { 502 } else { 468 }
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
$script:updateAvailable = $false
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

function Set-BusyState([bool]$value) {
    $script:busy = $value
    $folders.Enabled = -not $value
    $browse.Enabled = -not $value
    if ($isCheck) { $recursive.Enabled = -not $value }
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

$stopButton.Add_Click({
    if (-not $script:busy) { return }
    $stopButton.Enabled = $false
    $script:stopRequested = $true
    $statusLabel.Text = if ($isCheck) { 'Останавливаем проверку и сохраняем готовые результаты…' } else { 'Останавливаем задачу…' }
    $toolTip.SetToolTip($statusLabel, $statusLabel.Text)
    $script:runner.RequestStop()
})

$start.Add_Click({
    if ($script:busy) { return }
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
            $cliArgs = @('--folder', $selected)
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
    try {
        $dropZone.Visible = $false
        $logBox.Clear()
        $logBox.Visible = $true
        $anotherFolder.Visible = $true
        $script:stopRequested = $false
        $statusLabel.Text = 'Загружаем и проверяем обновление…'
        $toolTip.SetToolTip($statusLabel, $statusLabel.Text)
        $script:runner.Start($env:LENA_FADE_EXE, [string[]]@('--install-update'), $null, $false, 'update')
        Set-BusyState $true
        $workTimer.Start()
    } catch {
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
    }
    if ($snap.HasProgressPercent -and $progressBar.Visible) {
        $progressBar.Style = 'Continuous'
        $progressBar.MarqueeAnimationSpeed = 0
        $progressBar.Value = [Math]::Max(0, [Math]::Min(100, $snap.ProgressPercent))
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
            $payload = @{
                action = 'launch_update'
                target = [string]$res.target
                folder = $folders.Text.Trim()
                recursive = [bool]$recursive.Checked
            } | ConvertTo-Json -Compress
            [IO.File]::WriteAllText($env:LENA_FADE_SELECTION, $payload, (New-Object System.Text.UTF8Encoding($false)))
            Set-BusyState $false
            $form.DialogResult = 'OK'
            $form.Close()
            return
        }
        if ($snap.ExitCode -eq 2) {
            $statusLabel.Text = 'Обновление отменено.'
        } elseif ($null -ne $res -and -not [string]::IsNullOrWhiteSpace($res.error)) {
            $statusLabel.Text = 'Не удалось установить обновление: ' + $res.error
        } else {
            $statusLabel.Text = 'Не удалось установить обновление.'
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
        $e.Cancel = $true
        $script:closeAfterStop = $true
        $script:stopRequested = $true
        $stopButton.Enabled = $false
        $statusLabel.Text = 'Останавливаем задачу и закрываем окно…'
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
if (-not [string]::IsNullOrWhiteSpace($folders.Text) -and [IO.Directory]::Exists($folders.Text)) {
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
