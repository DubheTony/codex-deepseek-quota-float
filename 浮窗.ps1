Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$mutex = New-Object Threading.Mutex($false, 'Local\CodexQuotaFloat-v1')
if (-not $mutex.WaitOne(0)) { exit }
Add-Type @"
using System;
using System.Drawing;
using System.Runtime.InteropServices;
public static class WindowAnchor {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hwnd, out Rectangle bounds);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hwnd, ref Point point);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
}
"@ -ReferencedAssemblies System.Drawing
function Update-Anchor {
    if ($script:dragged) { return }
    $front = [WindowAnchor]::GetForegroundWindow()
    [uint32]$ownerId = 0
    [void][WindowAnchor]::GetWindowThreadProcessId($front,[ref]$ownerId)
    if ((Get-Process -Id $ownerId -ErrorAction SilentlyContinue).ProcessName -eq 'Code') {
        $script:codeWindow = $front
    }
    if (!$script:codeWindow -or ![WindowAnchor]::IsWindowVisible($script:codeWindow)) {
        $candidate = Get-Process Code -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
        if (!$candidate) {
            $script:codeWasMinimized = $true
            $form.WindowState = [Windows.Forms.FormWindowState]::Minimized
            return
        }
        $script:codeWindow = $candidate.MainWindowHandle
    }
    if ([WindowAnchor]::IsIconic($script:codeWindow)) {
        $script:codeWasMinimized = $true
        $form.WindowState = [Windows.Forms.FormWindowState]::Minimized
        return
    }
    if ($script:codeWasMinimized) {
        $script:codeWasMinimized = $false
        if ($form.WindowState -eq [Windows.Forms.FormWindowState]::Minimized) {
            $form.WindowState = [Windows.Forms.FormWindowState]::Normal
        }
    }
    $rect = [Drawing.Rectangle]::Empty
    if (![WindowAnchor]::GetClientRect($script:codeWindow,[ref]$rect)) { return }
    $corner = New-Object Drawing.Point($rect.Width,$rect.Height)
    if ([WindowAnchor]::ClientToScreen($script:codeWindow,[ref]$corner)) {
        $form.Location = New-Object Drawing.Point(($corner.X-$form.Width-4),($corner.Y-$form.Height-17))
    }
}
[Windows.Forms.Application]::EnableVisualStyles()
$form = New-Object Windows.Forms.Form
$form.FormBorderStyle = 'None'
$form.StartPosition = 'Manual'
$form.TopMost = $true
$form.ShowInTaskbar = $false
$form.AutoSize = $true
$form.AutoSizeMode = 'GrowAndShrink'
$form.BackColor = [Drawing.Color]::FromArgb(35,38,42)
$label = New-Object Windows.Forms.Label
$label.AutoSize = $true
$label.Padding = New-Object Windows.Forms.Padding(4,3,0,3)
$label.Margin = New-Object Windows.Forms.Padding(3,3,0,3)
$label.ForeColor = [Drawing.Color]::WhiteSmoke
$label.Font = New-Object Drawing.Font('Microsoft YaHei UI', 9)
$label.Text = "Codex：`n5h 余 —`n本周余 —`n重置卡剩余 —`n────────`nDeepseek —`n剩余：—"
$form.Controls.Add($label)
$area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.Location = New-Object Drawing.Point(($area.Right-217),($area.Bottom-48))
$tip = New-Object Windows.Forms.ToolTip
$menu = New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('退出', $null, { $form.Close() })
$label.ContextMenuStrip = $menu
$label.Add_MouseDown({ param($s,$e)
    if ($e.Button -eq 'Left') { $script:anchor = $e.Location; $label.Capture = $true }
})
$label.Add_MouseMove({ if ($label.Capture -and $script:anchor) {
    $script:dragged = $true; $cursor = [Windows.Forms.Cursor]::Position
    $form.Location = New-Object Drawing.Point(($cursor.X-$anchor.X),($cursor.Y-$anchor.Y))
}})
$label.Add_MouseUp({ $label.Capture = $false; $script:anchor = $null })
$reader = {
    $ErrorActionPreference = 'Stop'
    $exe = $null
    $extensionRoots = @(
        (Join-Path $env:USERPROFILE '.vscode\extensions'),
        (Join-Path $env:USERPROFILE '.vscode-insiders\extensions')
    )
    foreach ($extensionsRoot in $extensionRoots) {
        if (!(Test-Path -LiteralPath $extensionsRoot -PathType Container)) { continue }
        $extensions = Get-ChildItem -LiteralPath $extensionsRoot -Directory -Filter 'openai.chatgpt-*' |
            Sort-Object LastWriteTime -Descending
        foreach ($extension in $extensions) {
            $candidate = Join-Path $extension.FullName 'bin\windows-x86_64\codex.exe'
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                $exe = $candidate
                break
            }
        }
        if ($exe) { break }
    }
    if (-not $exe) {
        $command = Get-Command codex.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command) { $exe = $command.Source }
    }
    if (-not $exe) {
        $command = Get-Command codex.cmd -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command) {
            $root = Join-Path (Split-Path $command.Source) 'node_modules/@openai/codex'
            if (Test-Path -LiteralPath $root -PathType Container) {
                $exe = Get-ChildItem -LiteralPath $root -Filter codex.exe -Recurse |
                    Select-Object -First 1 -ExpandProperty FullName
            }
        }
    }
    if (-not $exe) { throw '找不到 Codex VS Code 扩展引擎或 Codex CLI。' }
    $p = New-Object Diagnostics.Process
    $p.StartInfo = New-Object Diagnostics.ProcessStartInfo($exe,'app-server')
    $p.StartInfo.UseShellExecute = $false
    $p.StartInfo.CreateNoWindow = $true
    $p.StartInfo.RedirectStandardInput = $true
    $p.StartInfo.RedirectStandardOutput = $true
    $p.StartInfo.RedirectStandardError = $true
    try {
        [void]$p.Start()
        $null = $p.StandardError.ReadToEndAsync()
        $p.StandardInput.WriteLine('{"id":1,"method":"initialize","params":{"clientInfo":{"name":"quota_float","version":"1.0"}}}')
        $deadline = [DateTime]::UtcNow.AddSeconds(18)
        while ([DateTime]::UtcNow -lt $deadline) {
            $task = $p.StandardOutput.ReadLineAsync()
            if (-not $task.Wait([Math]::Max(1,[int]($deadline-[DateTime]::UtcNow).TotalMilliseconds)) -or !$task.Result) { break }
            $msg = $task.Result | ConvertFrom-Json
            if ($msg.error) { throw '额度接口返回错误' }
            if ($msg.id -eq 1) {
                $p.StandardInput.WriteLine('{"method":"initialized"}')
                $p.StandardInput.WriteLine('{"id":2,"method":"account/rateLimits/read","params":{}}')
            } elseif ($msg.id -eq 2) {
                $limits = $msg.result.rateLimitsByLimitId.codex
                if (!$limits) { $limits = $msg.result.rateLimits }
                $values = @{}
                foreach ($window in $limits.primary,$limits.secondary) {
                    if ($null -ne $window.usedPercent) { $values[[int]$window.windowDurationMins] = ('{0:0.#}%' -f (100-$window.usedPercent)) }
                }
                $short = $values[300]; $week = $values[10080]
                if (!$short -and !$week) { throw '没有对应额度' }
                if (!$short) { $short='—' }; if (!$week) { $week='—' }
                $resetCredits = $msg.result.rateLimitResetCredits
                $resetCards = @($resetCredits.credits | Where-Object {
                    $_.status -eq 'available'
                })
                $resetCardCount = $resetCards.Count
                if ($null -ne $resetCredits.availableCount) {
                    $resetCardCount = [int]$resetCredits.availableCount
                }
                $earliestResetExpiry = $null
                foreach ($card in $resetCards) {
                    if ($null -ne $card.expiresAt -and (($null -eq $earliestResetExpiry) -or ([long]$card.expiresAt -lt [long]$earliestResetExpiry))) {
                        $earliestResetExpiry = [long]$card.expiresAt
                    }
                }
                return [PSCustomObject]@{
                    QuotaText = "Codex：`n5h 余 $short`n本周余 $week"
                    ResetCardCount = $resetCardCount
                    ResetCardExpiry = $earliestResetExpiry
                }
            }
        }
        throw '读取超时'
    } finally {
        if ($p.StartTime -and !$p.HasExited) { $p.StandardInput.Close(); if (!$p.WaitForExit(800)) { $p.Kill() } }
        $p.Dispose()
    }
}
. (Join-Path $PSScriptRoot '峰谷.ps1')
$calendarPath = Join-Path $PSScriptRoot 'ds-calendar.json'
$quotaText = "Codex：`n5h 余 —`n本周余 —"
$dsText = "Deepseek —`n剩余：—"
$lastMinute = ''
$nextCalendarUpdate = [datetime]::MinValue
$resetCardCount = 0
$resetCardExpiry = $null
$resetWarningShown = $false
$resetAlertStatePath = Join-Path $PSScriptRoot 'reset-alert-state.json'
function Get-ResetAlertState {
    if (-not (Test-Path -LiteralPath $script:resetAlertStatePath -PathType Leaf)) {
        return [PSCustomObject]@{ date = ''; confirmedPeriods = @() }
    }
    try {
        $state = Get-Content -LiteralPath $script:resetAlertStatePath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -eq $state.confirmedPeriods) { $state.confirmedPeriods = @() }
        return $state
    } catch {
        return [PSCustomObject]@{ date = ''; confirmedPeriods = @() }
    }
}
function Save-ResetAlertConfirmed([string]$dateKey, [string]$period) {
    $state = [ordered]@{ date = $dateKey; confirmedPeriods = @($period) }
    $existing = Get-ResetAlertState
    if ($existing.date -eq $dateKey) {
        $periods = @($existing.confirmedPeriods | ForEach-Object { [string]$_ })
        if ($periods -notcontains $period) { $periods += $period }
        $state.confirmedPeriods = $periods
    }
    $state | ConvertTo-Json -Compress | Set-Content -LiteralPath $script:resetAlertStatePath -Encoding UTF8
}
function Update-FloatLabel {
    $label.Text = "{0}`n重置卡剩余 {1}`n────────`n{2}" -f $script:quotaText,$script:resetCardCount,$script:dsText
    $form.Text = $label.Text.Replace("`n"," · ")
}
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 500
$nextRead = [datetime]::MinValue
$closedSignal = $null
try { $closedSignal = [Threading.EventWaitHandle]::OpenExisting('Local\CodexQuotaWindowsClosed') }
catch [Threading.WaitHandleCannotBeOpenedException] { }
$timer.Add_Tick({
    Update-Anchor
    if ($closedSignal -and $closedSignal.WaitOne(0)) { $form.Close(); return }
    $beijing = [datetime]::UtcNow.AddHours(8)
    $minuteKey = $beijing.ToString('yyyyMMddHHmm')
    if ($minuteKey -ne $script:lastMinute) {
        $script:lastMinute = $minuteKey
        try {
            $rules = Get-Content -LiteralPath $calendarPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $script:dsText = Get-DsDisplay $beijing $rules
        } catch { $script:dsText = "Deepseek —`n剩余：—" }
        Update-FloatLabel
        if ([datetime]::UtcNow -ge $script:nextCalendarUpdate) {
            $script:nextCalendarUpdate = [datetime]::UtcNow.AddHours(12)
            Start-Process node.exe -ArgumentList 'ds-update.js' -WorkingDirectory $PSScriptRoot -WindowStyle Hidden
        }
    }
    if ($script:job) {
        if (!$job.IsCompleted) { return }
        try {
            $result = $worker.EndInvoke($job)
            if (!$result) { throw '读取失败' }
            $data = $result[0]
            $script:quotaText = [string]$data.QuotaText
            $script:resetCardCount = [int]$data.ResetCardCount
            $script:resetCardExpiry = $data.ResetCardExpiry
            $tip.SetToolTip($label, ('更新于 {0:HH:mm:ss}；拖动移动，右键退出' -f (Get-Date)))
            if (!$script:resetWarningShown -and $script:resetCardCount -gt 0 -and $null -ne $script:resetCardExpiry) {
                $expiresUtc = [DateTimeOffset]::FromUnixTimeSeconds([long]$script:resetCardExpiry).UtcDateTime
                $nowUtc = [datetime]::UtcNow
                if ($expiresUtc -ge $nowUtc -and $expiresUtc -le $nowUtc.AddDays(3)) {
                    $expiresBeijing = $expiresUtc.AddHours(8)
                    $period = if ($beijing.Hour -lt 12) { 'morning' } else { 'afternoon' }
                    $dateKey = $beijing.ToString('yyyy-MM-dd')
                    $state = Get-ResetAlertState
                    $confirmedPeriods = @()
                    if ($state.date -eq $dateKey) { $confirmedPeriods = @($state.confirmedPeriods) }
                    if ($confirmedPeriods -notcontains $period) {
                        $script:resetWarningShown = $true
                        $timer.Stop()
                        try {
                            $result = [Windows.Forms.MessageBox]::Show(
                                ("有 {0} 张重置卡将在三天内过期：`n最早到期时间：{1:yyyy-MM-dd HH:mm}" -f $script:resetCardCount,$expiresBeijing),
                                'Codex 重置卡到期提醒',
                                [Windows.Forms.MessageBoxButtons]::OK,
                                [Windows.Forms.MessageBoxIcon]::Warning
                            )
                        } finally {
                            $timer.Start()
                        }
                        if ($result -eq [Windows.Forms.DialogResult]::OK) {
                            Save-ResetAlertConfirmed $dateKey $period
                        }
                    }
                }
                $script:resetWarningShown = $true
            }
        } catch { $script:quotaText = "Codex：`n5h 余 —`n本周余 —"; $tip.SetToolTip($label,'稍后自动重试；右键退出') }
        Update-FloatLabel
        $worker.Dispose(); $script:job = $null
        $script:nextRead = (Get-Date).AddMinutes(1)
    } elseif ((Get-Date) -ge $script:nextRead) {
        $script:worker = [PowerShell]::Create()
        [void]$worker.AddScript($reader.ToString())
        $script:job = $worker.BeginInvoke()
    }
})
$form.Add_Shown({ Update-Anchor })
$timer.Start()
try { [Windows.Forms.Application]::Run($form) }
finally {
    $timer.Stop()
    if ($script:job) { $worker.Stop(); $worker.Dispose() }
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
