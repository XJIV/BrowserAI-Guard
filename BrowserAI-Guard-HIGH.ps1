# =====================================================================================
#  BROWSERAI GUARD HIGH  -  the same guard, in a window with a living picture.
#  Plain PowerShell + WPF. No .exe, no downloads, no network.
#
#  This file has NO copy of the fix. It loads the functions of BrowserAI-Guard.ps1 (it must be
#  in the same folder) and calls them: Invoke-Fix and Invoke-Undo. Only the window is new.
#
#  It looks every 8 seconds and changes nothing until you press FIX or UNDO. Windows asks for
#  admin rights then, not before.
#
#  Start:                                 BrowserAI-Guard-HIGH.bat
#  Look only (made-up PC, buttons off):   BrowserAI-Guard-HIGH.bat -Preview
# =====================================================================================
param(
    [switch]$Preview,                                    # made-up PC, nothing can be changed
    [ValidateSet('check', 'caught', 'fix', 'model', 'undo')][string]$Scenario = 'check',   # preview only
    [ValidateSet('', 'LIVE', 'CALM', 'OFF')][string]$Motion = '',
    [ValidateSet('', 'Fix', 'Undo')][string]$Do = '',    # the admin window: do this now
    [switch]$NoWindow                                    # load the functions only (tests)
)

$ErrorActionPreference = 'Stop'
$BG_Version = '2.0.0'
$BG_Self = $PSCommandPath
$BG_Light = Join-Path $PSScriptRoot 'BrowserAI-Guard.ps1'
$BG_High = Join-Path $PSScriptRoot 'high'

# ------------------------------------------------------------------ the guard's own functions
# BrowserAI-Guard.ps1 ends with one "switch" that starts the chosen mode. Everything above it is
# functions and settings. This reads the file with the PowerShell parser and leaves the switch out.
function Get-BGLightText([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { throw 'BrowserAI-Guard.ps1 was not found. Keep it in the same folder as BrowserAI-Guard-HIGH.ps1.' }
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors -and $errors.Count) { throw "BrowserAI-Guard.ps1 could not be read: $($errors[0].Message)" }
    $keep = @($ast.EndBlock.Statements | Where-Object { $_ -isnot [System.Management.Automation.Language.SwitchStatementAst] })
    ($keep | ForEach-Object { $_.Extent.Text }) -join "`r`n"
}
$RemoveModel = $false                                    # the window has its own button for that
$BG_LightText = Get-BGLightText $BG_Light
. ([scriptblock]::Create($BG_LightText))

# ------------------------------------------------------------------ words
$BG_Locks = [ordered]@{
    GenAILocalFoundationalModelSettings = @('Never download the AI', 'The main lock. Chrome may not fetch the AI model any more.')
    BuiltInAIAPIsEnabled                = @('Sites cannot use the AI', 'The second main lock. A page or an ad cannot start the AI in Chrome.')
    GeminiSettings                      = @('Gemini in Chrome off', 'Turns off the Gemini helper.')
    AIModeSettings                      = @('AI in address bar off', 'The address bar goes back to being an address bar.')
    HelpMeWriteSettings                 = @('"Help me write" off', 'Chrome stops offering to write for you.')
    TabCompareSettings                  = @('AI tab compare off', 'Chrome stops comparing your tabs with AI.')
    CreateThemesSettings                = @('AI themes off', 'No AI-made themes.')
    DevToolsGenAiSettings               = @('AI in DevTools off', 'For developers. Off as well.')
    HistorySearchSettings               = @('AI history search off', 'Your history is not searched with AI.')
    SearchContentSharingSettings        = @('Page sharing off', 'What is on the page is not sent to Google search or Lens.')
}

# ------------------------------------------------------------------ look at the PC (read-only)
# Runs on its own thread, so the picture never stops. Same checks as Show-Check in BrowserAI-Guard.ps1.
$BG_LookText = @'
function Get-BGState([switch]$Quick, $Before) {
    # Quick: only what can change by itself. The AI use list is a big file, so it is read at the start and on CHECK NOW.
    $s = @{ Jobs = @(); Model = 0.0; Set = @{}; Usage = @(); Chrome = (Test-Path $UserData); Backup = (Test-Path $BackupFile); Error = $null }
    try {
        $s.Jobs = @(Get-BigBitsJobs | ForEach-Object { @{ Name = [string]$_.DisplayName; State = [string]$_.JobState
            Done = [double]$_.BytesTransferred; Total = [double]$_.BytesTotal; Chrome = ($_.DisplayName -like '*Chrome*Component*') } })
    } catch { $s.Error = "Background downloads could not be read: $($_.Exception.Message)" }
    if (Test-Path $ModelDir) { $s.Model = [double](Get-ChildItem $ModelDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum }
    $key = Get-Item -LiteralPath $PolicyKey -ErrorAction SilentlyContinue      # one read for all 10
    foreach ($n in $Policies.Keys) { $v = if ($key) { $key.GetValue($n) } else { $null }; $s.Set[$n] = ($null -ne $v -and [string]$v -eq [string]$Policies[$n].Value) }
    if ($Quick -and $Before) { $s.Usage = $Before.Usage; return $s }
    try {
        $f = Join-Path $UserData 'Local State'
        if (Test-Path $f) {
            $u = (Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json).optimization_guide.model_execution.last_usage_by_feature
            if ($u) { $s.Usage = @($u.PSObject.Properties | ForEach-Object { @{ Name = $_.Name; When = [DateTime]::FromFileTimeUtc([Int64]$_.Value * 10).ToLocalTime() } } | Sort-Object { $_.When } -Descending) }
        }
    } catch { }
    $s
}
'@
. ([scriptblock]::Create($BG_LookText))

function Get-BGPreviewState([string]$Scenario) {
    $on = $Scenario -eq 'fix'
    $s = @{ Jobs = @(); Model = 0.0; Set = @{}; Usage = @(@{ Name = 'summarize'; When = [DateTime]'2026-12-20 21:14' }); Chrome = $true; Backup = $on; Error = $null }
    foreach ($n in $BG_Locks.Keys) { $s.Set[$n] = $on }
    if ($Scenario -eq 'caught') { $s.Jobs = @(@{ Name = 'Chrome Component Updater'; State = 'Transferring'; Done = 2.48 * 1GB; Total = 4.27 * 1GB; Chrome = $true }) }
    if ($Scenario -eq 'model') { $s.Model = 4.27 * 1GB }
    $s
}

# ------------------------------------------------------------------ what the window says (pure: state in, words out)
function Get-BGView($S) {
    $set = @($S.Set.Values | Where-Object { $_ }).Count
    $main = $S.Set['GenAILocalFoundationalModelSettings'] -and $S.Set['BuiltInAIAPIsEnabled']
    $job = @($S.Jobs | Where-Object { $_.Chrome }) | Select-Object -First 1
    $other = @($S.Jobs | Where-Object { -not $_.Chrome }) | Select-Object -First 1
    $v = @{ Bad = $false; Set = $set; Main = [bool]$main; Job = [bool]$job; Goal = @{ Bad = 0; A = 0; B = 0; C = 0 } }
    if ($main) { $v.Goal.B = 1 }
    if ($job) {
        $part = [Math]::Max(0.0, [Math]::Min(1.0, $job.Done / $job.Total))
        $v.Bad = $true; $v.Big = 'CAUGHT IN THE ACT'
        $v.Small = "Chrome is downloading $(Format-Size $job.Total) in the background. $([Math]::Floor($part * 100)) % is here. Nobody asked you."
        $v.Head = 'What to do now'; $v.Text = 'Press FIX. It stops the download and sets all 10 locks. Your old settings are saved first.'
        $v.Goal = @{ Bad = 1; A = [Math]::Max(0.12, $part); B = 0; C = 0 }
    } elseif ($S.Model -gt 0) {
        $v.Goal.A = 1
        if ($main) {
            $v.Big = 'LOCKED UP'; $v.Small = "$set of 10 locks set. But the brain still takes $(Format-Size $S.Model) on your disk."
            $v.Head = 'Want the space back?'; $v.Text = 'Close Chrome, then press DELETE THE AI. The locks stop Chrome from fetching it again.'
            $v.Goal.C = 1
        } else {
            $v.Bad = $true; $v.Big = 'IT IS ALREADY HERE'; $v.Small = "Chrome keeps an AI model on your disk. It takes $(Format-Size $S.Model)."
            $v.Head = 'What to do now'; $v.Text = 'Press FIX first, so it cannot come back. Then close Chrome and press DELETE THE AI.'
            $v.Goal.Bad = 1
        }
    } elseif ($main) {
        $v.Big = 'LOCKED UP'; $v.Small = "$set of 10 locks set. The brain stays in its cage."
        $v.Head = '"Managed by your organization"?'; $v.Text = 'Chrome says this after the fix. It is normal and not a hack: it means the locks work. Restart Chrome after FIX.'
        $v.Goal.A = 1; $v.Goal.C = 1
    } else {
        $v.Big = 'DOOR IS OPEN'; $v.Small = $(if ($set) { "Only $set of 10 locks set. " } else { '' }) + 'No AI model here yet. But a website can start the download with one click.'
        $v.Head = 'Did your ping just die?'; $v.Text = 'Chrome may be downloading a 4 GB AI brain behind your back. This window looks every 8 seconds. Press FIX to lock the door.'
    }
    if (-not $S.Chrome -and -not $job -and -not $main) {
        $v.Big = 'NO CHROME HERE'; $v.Small = 'Google Chrome was not found for this Windows user. There is nothing to guard.'
        $v.Head = 'Another browser?'; $v.Text = 'This tool is made for Google Chrome. Edge and other browsers are not covered.'
    }
    if ($other) { $v.Text += "`n`nAnother big download is running: $($other.Name), $(Format-Size $other.Total). It is not from Chrome's AI, so it is left alone." }
    if ($S.Error) { $v.Text += "`n`n$($S.Error)" }
    $v
}

function Get-BGBoxes($S) {
    $job = @($S.Jobs | Where-Object { $_.Chrome }).Count -gt 0
    foreach ($n in $BG_Locks.Keys) {
        $on = [bool]$S.Set[$n]; $main = $n -in 'GenAILocalFoundationalModelSettings', 'BuiltInAIAPIsEnabled'
        New-LookBox $BG_Locks[$n][0] $(if ($on) { 'LOCKED' } elseif ($job -and $main) { 'OPEN' } else { 'NOT SET' }) $BG_Locks[$n][1] ($job -and $main -and -not $on) (-not $on)
    }
}

function Get-BGUsageText($S) {
    if (-not @($S.Usage).Count) { return 'Chrome has no AI use written down.' }
    $l = @($S.Usage | Select-Object -First 6 | ForEach-Object { '{0}: {1:yyyy-MM-dd HH:mm}' -f $_.Name, $_.When })
    ($l -join "`n") + "`n`nCompare the time with your browser history to find the website. Same time is a hint, not proof."
}

# ------------------------------------------------------------------ actions
# The only ways this window changes anything. In -Preview they return at once and run nothing.
function Invoke-BGAction([ValidateSet('Fix', 'Undo')][string]$What) {
    if ($script:BG.Preview) { return 'PREVIEW' }
    if (Test-Admin) {
        $r = @{ Lines = @(); Error = $null }
        try { $r.Lines = @(& { if ($What -eq 'Fix') { Invoke-Fix } else { Invoke-Undo } } 6>&1 | ForEach-Object { "$_".Trim() } | Where-Object { $_ }) }
        catch { $r.Error = $_.Exception.Message }
        $script:BG.Last = $r
        return 'DONE'
    }
    # Not admin: start this window again with admin rights. Windows shows its normal prompt.
    $a = "-NoProfile -ExecutionPolicy Bypass -File `"$BG_Self`" -Do $What"
    if ($script:BG.Picked) { $a += " -Motion $($script:BG.Motion)" }
    try { Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $a -Verb RunAs -ErrorAction Stop; 'ELEVATED' }
    catch { 'DECLINED' }
}

function Remove-BGModel {
    # Same folder and same rule as "-Mode Fix -RemoveModel": only when Chrome is closed.
    if ($script:BG.Preview) { return 'PREVIEW' }
    if (Get-Process chrome -ErrorAction SilentlyContinue) { return 'CHROME' }
    if (-not (Test-Path -LiteralPath $ModelDir)) { return 'GONE' }
    Remove-Item -LiteralPath $ModelDir -Recurse -Force
    'DONE'
}

# ------------------------------------------------------------------ window
$BG_Body = @'
<Grid>
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="184"/></Grid.RowDefinitions>
  <WrapPanel>
    <Button x:Name="FixBtn" Style="{StaticResource Main}" Content="FIX"/>
    <Button x:Name="UndoBtn" Content="UNDO"/>
    <Button x:Name="CheckBtn" Content="CHECK NOW"/>
    <Button x:Name="UsageBtn" Content="WHEN WAS THE AI USED?"/>
    <Button x:Name="DeleteBtn" Content="DELETE THE AI" Visibility="Collapsed"/>
  </WrapPanel>
  <Grid Grid.Row="1">
    <Grid.ColumnDefinitions><ColumnDefinition Width="5*"/><ColumnDefinition Width="2*"/></Grid.ColumnDefinitions>
    <ListBox x:Name="Boxes" Style="{StaticResource Boxes}" AutomationProperties.Name="The 10 locks"/>
    <Grid Grid.Column="1">{TELL}</Grid>
  </Grid>
</Grid>
'@

function Update-BGWindow([switch]$KeepTell) {
    $bg = $script:BG; $ui = $bg.Ui; $s = $bg.State
    if (-not $s) { return }
    $v = Get-BGView $s
    if ($bg.View -and $bg.View.Big -ne $v.Big -and -not $KeepTell) { $bg.Hold = $false }       # news wins over an open explanation
    $bg.View = $v
    Set-LookSay $ui $v.Big $v.Small $v.Bad
    Set-LookGoal $v.Goal
    $rows = @(Get-BGBoxes $s); $sig = ($rows | ForEach-Object { $_.Say }) -join '|'
    if ($sig -ne $bg.RowSig) { $bg.RowSig = $sig; $i = $ui.Boxes.SelectedIndex; $bg.Quiet = $true; $ui.Boxes.ItemsSource = $rows; $ui.Boxes.SelectedIndex = $i; $bg.Quiet = $false }
    if (-not $KeepTell -and -not $bg.Hold) { Set-LookTell $ui $v.Head $v.Text }
    $ui.FixBtn.IsEnabled = -not $bg.Preview -and ($v.Set -lt 10 -or $v.Job)
    $ui.UndoBtn.IsEnabled = -not $bg.Preview -and $s.Backup
    $ui.DeleteBtn.Visibility = if ($s.Model -gt 0) { 'Visible' } else { 'Collapsed' }
    $ui.DeleteBtn.IsEnabled = -not $bg.Preview
}

function Set-BGHold([string]$Head, [string]$Text) { $script:BG.Hold = $true; Set-LookTell $script:BG.Ui $Head $Text }

function Update-BGMotion {
    $bg = $script:BG
    $paused = $bg.Reduce -and -not $bg.Picked
    $bg.Ui.MotionBtn.Content = 'MOTION: ' + $(if ($paused) { 'PAUSED (TAP)' } else { $bg.Motion })
    $run = -not $paused -and $bg.Motion -ne 'OFF' -and $bg.Ui.Window.WindowState -ne 'Minimized'
    Set-LookMotion $run $(if ($bg.Motion -eq 'CALM') { 0.5 } else { 1.0 }) $(if ($bg.Motion -eq 'CALM') { 12 } else { 24 })
}

function Show-BGResult([string]$What) {
    # After FIX or UNDO in the admin window.
    $bg = $script:BG; $r = $bg.Last
    $bg.State = Get-BGState
    Update-BGWindow
    if ($r.Error) { Set-BGHold "$($What.ToUpper()) did not finish" $r.Error }
    elseif ($What -eq 'Fix') {
        $stop = @($r.Lines | Where-Object { $_ -like 'cancelled*' })
        Set-BGHold 'Done. Restart Chrome now.' ($(if ($stop.Count) { "The download was stopped.`n" } else { '' }) + 'Chrome will say "Managed by your organization". That is normal and not a hack: it means the locks work. UNDO puts your old settings back.')
    } else { Set-BGHold 'All put back' 'Every setting is as it was before FIX. Restart Chrome.' }
}

function Start-BGWatch {
    # Looks at the PC every 8 seconds on its own thread (20 when minimized). Read-only.
    $sync = [hashtable]::Synchronized(@{ State = $null; Count = 0; Stop = $false; Now = $false; Slow = $false; Error = $null })
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({
        param($LightText, $LookText, $Sync)
        $RemoveModel = $false
        try {
            . ([scriptblock]::Create($LightText)); . ([scriptblock]::Create($LookText))
            [Threading.Thread]::CurrentThread.Priority = 'BelowNormal'
            $last = $null
            while (-not $Sync.Stop) {
                $quick = $last -and -not $Sync.Now
                $Sync.Now = $false
                try { $last = Get-BGState -Quick:$quick -Before $last; $Sync.State = $last; $Sync.Error = $null }
                catch { $Sync.Error = $_.Exception.Message }                   # tries again next time
                $Sync.Count++
                $end = [DateTime]::UtcNow.AddSeconds($(if ($Sync.Slow) { 20 } else { 8 }))
                while (-not $Sync.Stop -and -not $Sync.Now -and [DateTime]::UtcNow -lt $end) { [Threading.Thread]::Sleep(200) }
            }
        } catch { $Sync.Error = $_.Exception.Message; $Sync.Count++ }
    }).AddArgument($BG_LightText).AddArgument($BG_LookText).AddArgument($sync)
    $script:BG.Watch = @{ PS = $ps; Handle = $ps.BeginInvoke(); Sync = $sync; Seen = 0 }
}

function New-BGWindow {
    $ui = New-LookWindow -Folder $BG_High -Title "BrowserAI Guard HIGH $BG_Version" -Name 'BROWSERAI GUARD' -Body $BG_Body
    $ui.HeadLine.Text = 'Chrome can take 4 GB for an AI you never asked for. Not here.'
    $script:BG = @{
        Ui = $ui; Preview = [bool]$Preview; State = $null; View = $null; Last = $null; Watch = $null; Hold = $false; Quiet = $false; RowSig = ''
        Motion = $(if ($Motion) { $Motion } else { 'LIVE' }); Picked = [bool]$Motion; Reduce = -not [Windows.SystemParameters]::ClientAreaAnimation
    }
    if ($Preview) { $ui.ModeChip.Visibility = 'Visible'; $ui.ModeText.Text = 'PREVIEW: CHANGES NOTHING' }
    elseif (Test-Admin) { $ui.ModeChip.Visibility = 'Visible'; $ui.ModeText.Text = 'ADMIN' }
    Set-LookSay $ui 'LOOKING...' 'Reading Chrome''s settings and the background downloads.'
    $ui
}

function Show-BGWindow {
    $ui = New-BGWindow; $bg = $script:BG; $win = $ui.Window
    $ui.MotionBtn.Add_Click({
        $bg = $script:BG
        if ($bg.Reduce -and -not $bg.Picked) { $bg.Motion = 'LIVE' }
        else { $o = @('LIVE', 'CALM', 'OFF'); $bg.Motion = $o[([array]::IndexOf($o, $bg.Motion) + 1) % 3] }
        $bg.Picked = $true; Update-BGMotion
    })
    $ui.Boxes.Add_SelectionChanged({
        if ($script:BG.Quiet) { return }
        $it = $script:BG.Ui.Boxes.SelectedItem
        if ($it) { Set-BGHold $it.Key $it.Text } else { $script:BG.Hold = $false; Update-BGWindow }
    })
    $ui.CheckBtn.Add_Click({
        $bg = $script:BG; $bg.Hold = $false; $bg.Quiet = $true; $bg.Ui.Boxes.SelectedIndex = -1; $bg.Quiet = $false
        if ($bg.Watch) { $bg.Watch.Sync.Now = $true; Set-LookSay $bg.Ui 'LOOKING...' 'Reading Chrome''s settings and the background downloads.' } else { Update-BGWindow }
    })
    $ui.UsageBtn.Add_Click({ if ($script:BG.State) { Set-BGHold 'When Chrome used its AI' (Get-BGUsageText $script:BG.State) } })
    foreach ($w in 'Fix', 'Undo') {
        $ui["${w}Btn"].Tag = $w
        $ui["${w}Btn"].Add_Click({
            param($s, $e)
            switch (Invoke-BGAction $s.Tag) {
                'DONE'     { Show-BGResult $s.Tag }
                'ELEVATED' { $script:BG.Ui.Window.Close() }                # the admin window takes over
                'DECLINED' { Set-BGHold 'Nothing was changed' 'Windows did not get your permission (admin rights).' }
            }
        })
    }
    $ui.DeleteBtn.Add_Click({
        $q = "Delete Chrome's AI model from this PC?`n`n$ModelDir`n`nThis cannot be undone. Chrome can download it again only if the locks are off."
        if ([Windows.MessageBox]::Show($q, 'BrowserAI Guard', 'YesNo', 'Warning', 'No') -ne 'Yes') { return }
        try {
            switch (Remove-BGModel) {
                'CHROME' { Set-BGHold 'Close Chrome first' 'Chrome is still open. Close every window, and also the small Chrome icon next to the clock. Then try again.' }
                default  { Set-BGHold 'The AI is gone' 'Your disk space is back.'; if ($script:BG.Watch) { $script:BG.Watch.Sync.Now = $true } }
            }
        } catch { Set-BGHold 'It was not deleted' $_.Exception.Message }
    })
    $win.Add_StateChanged({ Update-BGMotion; if ($script:BG.Watch) { $script:BG.Watch.Sync.Slow = ($script:BG.Ui.Window.WindowState -eq 'Minimized') } })
    $bg.Poll = New-Object Windows.Threading.DispatcherTimer; $bg.Poll.Interval = [TimeSpan]::FromMilliseconds(400)
    $bg.Poll.Add_Tick({
        $bg = $script:BG; $w = $bg.Watch
        if (-not $w -or $w.Sync.Count -eq $w.Seen) { return }
        $w.Seen = $w.Sync.Count
        if ($w.Sync.Error) { Set-LookSay $bg.Ui 'COULD NOT LOOK' $w.Sync.Error $true; $bg.View = $null; return }
        $bg.State = $w.Sync.State; Update-BGWindow
    })
    $win.Add_Closed({
        $bg = $script:BG; $bg.Poll.Stop()
        if ($bg.Watch) { $bg.Watch.Sync.Stop = $true; if ($bg.Watch.Handle.AsyncWaitHandle.WaitOne(3000)) { $bg.Watch.PS.Dispose() } }
    })
    $win.Add_ContentRendered({
        $bg = $script:BG
        if ($bg.Started) { return }
        $bg.Started = $true
        $l = Start-LookPicture -Ui $bg.Ui -Folder $BG_High -Speeds @{ A = 0.8 } -Pose { param($P) (1.0 + $P.GazeX * 0.5 + [Math]::Sin($P.T * 0.4) * 0.25), ($P.GazeY * 0.35 + 0.12) }
        if (-not $l.Pic.Ok) { $bg.Ui.MotionBtn.Visibility = 'Collapsed'; $bg.Ui.HeadLine.Text = $l.Pic.Error }
        if ($bg.Preview) { $bg.State = Get-BGPreviewState $Scenario; Update-BGWindow }
        else {
            if ($Do) { [void](Invoke-BGAction $Do); Show-BGResult $Do }
            Start-BGWatch; $bg.Poll.Start()
        }
        Update-BGMotion
    })
    [void]$win.ShowDialog()
}

# ------------------------------------------------------------------ start
if ($NoWindow) { return }
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') { Write-Host 'Please start this with BrowserAI-Guard-HIGH.bat (it needs a normal PowerShell window).'; exit 1 }
if ($Preview) { $Do = '' }
if ($Do -and -not (Test-Admin)) { Write-Host "This part needs admin rights. Start BrowserAI-Guard-HIGH.bat and press $($Do.ToUpper())."; exit 1 }
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
. (Join-Path $BG_High 'Picture.ps1')
. (Join-Path $BG_High 'Look.ps1')
Show-BGWindow
