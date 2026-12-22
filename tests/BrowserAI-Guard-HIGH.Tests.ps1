# Tests for the HIGH window (BrowserAI-Guard-HIGH.ps1). Run:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\BrowserAI-Guard-HIGH.Tests.ps1
# Loads the functions only (-NoWindow). Changes nothing on the PC: every step that could change
# something is replaced by a fake that only writes down that it was called.
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$highPath = Join-Path $root 'BrowserAI-Guard-HIGH.ps1'
$launcher = Join-Path $root 'BrowserAI-Guard-HIGH.bat'
. $highPath -NoWindow
$ErrorActionPreference = 'Continue'

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
. (Join-Path $root 'high\Picture.ps1')
. (Join-Path $root 'high\Look.ps1')

$script:pass = 0; $script:fail = 0
function Assert-Eq($Name, $Expected, $Actual) {
    if ("$Expected" -eq "$Actual") { $script:pass++; Write-Host "PASS  $Name" -ForegroundColor Green }
    else { $script:fail++; Write-Host "FAIL  $Name : expected [$Expected] got [$Actual]" -ForegroundColor Red }
}
function Assert-True($Name, $Cond) { Assert-Eq $Name 'True' ([bool]$Cond) }

# ---------- it uses the functions of BrowserAI-Guard.ps1 ----------
foreach ($f in 'Invoke-Fix', 'Invoke-Undo', 'Get-BigBitsJobs', 'Get-PolicyValue', 'Test-Admin', 'Format-Size') { Assert-True "light: $f is loaded" (Test-Path "function:\$f") }
Assert-Eq   'light: 10 policies' 10 $Policies.Count
Assert-Eq   'words: every policy has a name, same order' ($Policies.Keys -join ' ') ($BG_Locks.Keys -join ' ')
Assert-True 'light: the start switch is left out' ($BG_LightText -notmatch "(?m)^switch \(\`$Mode\)")
$own = @([regex]::Matches([IO.File]::ReadAllText($highPath), '(?m)^function ([\w-]+)') | ForEach-Object { $_.Groups[1].Value })
Assert-True 'high: no copy of a light function' (-not ($own | Where-Object { $_ -notlike '*-BG*' }))

# ---------- state -> words ----------
$v = Get-BGView (Get-BGPreviewState 'check')
Assert-True 'check: door is open, not red' ($v.Big -eq 'DOOR IS OPEN' -and -not $v.Bad -and $v.Goal.B -eq 0)
$v = Get-BGView (Get-BGPreviewState 'caught')
Assert-True 'caught: red, says how much' ($v.Bad -and $v.Big -eq 'CAUGHT IN THE ACT' -and $v.Small -match '58 %' -and [Math]::Abs($v.Goal.A - 0.58) -lt 0.01)
$v = Get-BGView (Get-BGPreviewState 'fix')
Assert-True 'fix: cage is closed' ($v.Big -eq 'LOCKED UP' -and $v.Goal.B -eq 1 -and -not $v.Bad -and $v.Set -eq 10)
$v = Get-BGView (Get-BGPreviewState 'model')
Assert-True 'model on disk: red until locked' ($v.Bad -and $v.Big -eq 'IT IS ALREADY HERE')
$s = Get-BGPreviewState 'fix'; $s.Model = 4GB; $v = Get-BGView $s
Assert-True 'model on disk but locked: not red, offers to delete' (-not $v.Bad -and $v.Text -like '*DELETE THE AI*')
$s = Get-BGPreviewState 'fix'; $s.Jobs = (Get-BGPreviewState 'caught').Jobs
Assert-True 'a running download wins over the locks' ((Get-BGView $s).Big -eq 'CAUGHT IN THE ACT')
$s = Get-BGPreviewState 'check'; $s.Set['GeminiSettings'] = $true; $v = Get-BGView $s
Assert-True 'some locks are not enough' ($v.Big -eq 'DOOR IS OPEN' -and $v.Small -like 'Only 1 of 10*')
$s = Get-BGPreviewState 'check'; $s.Jobs = @(@{ Name = 'Windows Update'; State = 'Transferring'; Done = 1GB; Total = 3GB; Chrome = $false }); $v = Get-BGView $s
Assert-True 'another download is named, not blamed' (-not $v.Bad -and $v.Text -like '*Windows Update*left alone*')
$s = Get-BGPreviewState 'check'; $s.Chrome = $false
Assert-Eq   'no Chrome' 'NO CHROME HERE' (Get-BGView $s).Big
$b = @(Get-BGBoxes (Get-BGPreviewState 'caught'))
Assert-Eq   'boxes: 10, only the two main ones red' '10 2' "$($b.Count) $(@($b | Where-Object { $_.Alert }).Count)"
Assert-True 'boxes: every lock is explained' (-not ($b | Where-Object { -not $_.Text }))
Assert-True 'usage: says it is a hint, not proof' ((Get-BGUsageText (Get-BGPreviewState 'check')) -like '*not proof*')
$s = Get-BGPreviewState 'check'; $s.Usage = @()
Assert-True 'usage: nothing written down' ((Get-BGUsageText $s) -like '*no AI use*')

# ---------- reading the real PC changes nothing and has every field ----------
$r = Get-BGState
Assert-Eq   'read: 10 locks read' 10 $r.Set.Count
Assert-True 'read: quick look keeps the slow part' ((Get-BGState -Quick -Before @{ Usage = @('x') }).Usage[0] -eq 'x')

# ---------- preview never runs anything ----------
$script:calls = New-Object System.Collections.Generic.List[string]
function Invoke-Fix { $script:calls.Add('Invoke-Fix'); Write-Host '  cancelled BITS job: x' }
function Invoke-Undo { $script:calls.Add('Invoke-Undo'); throw 'no backup' }
function Start-Process { $script:calls.Add("Start-Process $args"); if ($script:decline) { throw 'no' } }
function Remove-Item { $script:calls.Add('Remove-Item') }
function Get-Process { $script:chrome }
$script:BG = @{ Preview = $true; Motion = 'CALM'; Picked = $true; Last = $null }
Assert-Eq   'preview: Fix' 'PREVIEW' (Invoke-BGAction 'Fix')
Assert-Eq   'preview: Undo' 'PREVIEW' (Invoke-BGAction 'Undo')
Assert-Eq   'preview: Delete' 'PREVIEW' (Remove-BGModel)
Assert-Eq   'preview: nothing was called' 0 $script:calls.Count

# ---------- not admin: asks Windows; admin: calls the light functions ----------
$script:BG.Preview = $false
function Test-Admin { $script:isAdmin }
$script:isAdmin = $false
Assert-Eq   'not admin: starts itself again with the Windows prompt' 'ELEVATED' (Invoke-BGAction 'Fix')
Assert-True 'not admin: only itself, only -Do Fix' ($script:calls.Count -eq 1 -and $script:calls[0] -like '*BrowserAI-Guard-HIGH.ps1" -Do Fix -Motion CALM*RunAs*')
$script:decline = $true
Assert-Eq   'not admin: "No" changes nothing' 'DECLINED' (Invoke-BGAction 'Undo')
$script:calls.Clear(); $script:isAdmin = $true
Assert-Eq   'admin: Fix' 'DONE' (Invoke-BGAction 'Fix')
Assert-Eq   'admin: Fix calls Invoke-Fix once' 'Invoke-Fix' ($script:calls -join ' ')
Assert-True 'admin: what it said is kept' ($script:BG.Last.Lines[0] -like 'cancelled*')
$null = Invoke-BGAction 'Undo'
Assert-Eq   'admin: an error is kept, not lost' 'no backup' $script:BG.Last.Error
$script:calls.Clear(); $script:chrome = 'chrome'
Assert-Eq   'delete: not while Chrome is open' 'CHROME' (Remove-BGModel)
Assert-Eq   'delete: nothing was deleted' 0 $script:calls.Count
Microsoft.PowerShell.Management\Remove-Item function:\Invoke-Fix, function:\Invoke-Undo, function:\Start-Process, function:\Remove-Item, function:\Get-Process, function:\Test-Admin

function Test-Layout($Ui, [double]$W, [double]$H) {
    # Measured sizes only, no drawing. Returns the names of parts that do not fit.
    $r = $Ui.Window.Content; $Ui.Window.Content = $null
    try {
        $box = New-Object Windows.Controls.ContentControl; $box.Resources = $Ui.Window.Resources; $box.FontFamily = $Ui.Window.Resources['Mono']; $box.FontSize = 14; $box.Content = $r
        $box.Measure((New-Object Windows.Size $W, $H)); $box.Arrange((New-Object Windows.Rect 0, 0, $W, $H)); $box.UpdateLayout()
        if ($Ui.Stage.ActualHeight -lt 200) { "Stage $($Ui.Stage.ActualHeight)" }
        foreach ($k in $Ui.Keys) {
            $e = $Ui[$k]
            if ($e -isnot [Windows.Controls.Button] -and $e -isnot [Windows.Controls.RadioButton] -and $e -isnot [Windows.Controls.CheckBox]) { continue }
            $up = $e; $on = $true; while ($up -and $up -ne $r) { if ($up.Visibility -ne 'Visible') { $on = $false }; $up = [Windows.Media.VisualTreeHelper]::GetParent($up) }
            if (-not $on) { continue }
            if ($e.ActualWidth -lt 5 -or [Windows.Controls.Primitives.LayoutInformation]::GetLayoutClip($e)) { "$k is cut off"; continue }
            $a = $e.TranslatePoint((New-Object Windows.Point 0, 0), $r); $b = $e.TranslatePoint((New-Object Windows.Point $e.ActualWidth, $e.ActualHeight), $r)
            if ($a.X -lt -0.5 -or $a.Y -lt -0.5 -or $b.X -gt $r.ActualWidth + 0.5 -or $b.Y -gt $r.ActualHeight + 0.5 -or $e.DesiredSize.Width -gt $e.ActualWidth + $e.Margin.Left + $e.Margin.Right + 0.5) { $k }
        }
        # buttons on one line must not cover each other
        $line = @($Ui.Keys | Where-Object { ($Ui[$_] -is [Windows.Controls.Button] -or $Ui[$_] -is [Windows.Controls.RadioButton]) -and $Ui[$_].ActualWidth -gt 0 -and $Ui[$_].Visibility -eq 'Visible' } | ForEach-Object {
            $q = $Ui[$_].TranslatePoint((New-Object Windows.Point 0, 0), $r); [pscustomobject]@{ K = $_; X = $q.X; Y = [Math]::Round($q.Y); R = $q.X + $Ui[$_].ActualWidth } } | Sort-Object Y, X)
        for ($i = 1; $i -lt $line.Count; $i++) { if ([Math]::Abs($line[$i].Y - $line[$i - 1].Y) -lt 5 -and $line[$i].X -lt $line[$i - 1].R - 0.5) { "$($line[$i - 1].K) covers $($line[$i].K)" } }
    } finally { $box.Content = $null; $Ui.Window.Content = $r }
}

# ---------- the real Fix and Undo, on a throwaway key and folder of our own ----------
# Only the admin check, the download list and the places are replaced. The code that runs is the real one.
. ([scriptblock]::Create($BG_LightText))
function Test-Admin { $true }
function Get-BigBitsJobs { @() }
$PolicyKey = 'HKCU:\Software\_BrowserAIGuardTest_' + [guid]::NewGuid().ToString('N')
$BackupDir = Join-Path ([IO.Path]::GetTempPath()) ('_bgtest_' + [guid]::NewGuid().ToString('N')); $BackupFile = Join-Path $BackupDir 'backup.json'
function Get-Values { $k = Get-Item -LiteralPath $PolicyKey -ErrorAction SilentlyContinue; if (-not $k) { return 'no key' }; (@($k.GetValueNames() | Sort-Object | ForEach-Object { "$_=$($k.GetValue($_))" }) + @($k.GetSubKeyNames() | ForEach-Object { "[$_]" })) -join ' ' }
try {
    # 1. a PC with policies of its own: a value, a list (a key inside), and one of ours with another number
    $null = New-Item -Path $PolicyKey; $null = New-Item -Path "$PolicyKey\ExtensionInstallForcelist"
    $null = New-ItemProperty -Path $PolicyKey -Name 'HomepageLocation' -Value 'https://example.com'
    $null = New-ItemProperty -Path $PolicyKey -Name 'GeminiSettings' -Value 0 -PropertyType DWord
    $before = Get-Values
    Invoke-Fix 6>$null
    $k = Get-Item -LiteralPath $PolicyKey
    Assert-Eq   'real fix: all 10 set' 10 @($Policies.Keys | Where-Object { $k.GetValue($_) -eq $Policies[$_].Value }).Count
    Assert-True 'real fix: other policies survive' ($k.GetValue('HomepageLocation') -eq 'https://example.com' -and $k.GetSubKeyNames() -contains 'ExtensionInstallForcelist')
    Invoke-Fix 6>$null
    Invoke-Undo 6>$null
    Assert-Eq   'real undo: exactly as before, also after two fixes' $before (Get-Values)
    Assert-True 'real undo: the backup is used up' (-not (Test-Path $BackupFile))
    # 2. a PC without any Chrome policy
    Remove-Item -LiteralPath $PolicyKey -Recurse -Force
    Invoke-Fix 6>$null
    Assert-Eq   'real fix: makes a missing key' 10 (Get-Item -LiteralPath $PolicyKey).ValueCount
    Invoke-Undo 6>$null
    Assert-Eq   'real undo: leaves nothing behind' 'no key' (Get-Values)
} finally { Remove-Item -LiteralPath $PolicyKey, $BackupDir -Recurse -Force -ErrorAction SilentlyContinue }
Assert-True 'real fix: nothing of the test is left' (-not (Test-Path $PolicyKey) -and -not (Test-Path $BackupDir))
. $highPath -NoWindow

# ---------- the window (built, never shown) ----------
$Preview = $true
foreach ($sc in 'check', 'caught', 'fix', 'model') {
    $ui = New-BGWindow
    $script:BG.State = Get-BGPreviewState $sc
    Update-BGWindow
    Assert-Eq   "window ${sc}: big words" (Get-BGView $script:BG.State).Big $ui.SayBig.Text
    Assert-True "window ${sc}: buttons are off in preview" (-not $ui.FixBtn.IsEnabled -and -not $ui.UndoBtn.IsEnabled -and -not $ui.DeleteBtn.IsEnabled)
    foreach ($size in @(@(1264, 821), @(1024, 641))) { Assert-Eq "layout $sc $($size -join 'x'): everything fits" '' ((Test-Layout $ui $size[0] $size[1]) -join ', ') }
}
$script:BG.Preview = $false; $script:BG.State = Get-BGPreviewState 'check'; Update-BGWindow; Set-BGHold 'x' 'y'
$script:BG.State = Get-BGPreviewState 'caught'; Update-BGWindow
Assert-Eq   'window: news wins over an open explanation' 'What to do now' $ui.TellHead.Text
$script:BG.State = Get-BGPreviewState 'fix'; Update-BGWindow
Assert-True 'window: locked = nothing to fix, UNDO on' (-not $ui.FixBtn.IsEnabled -and $ui.UndoBtn.IsEnabled)
$script:BG.State = Get-BGPreviewState 'check'; Update-BGWindow
Assert-True 'window: open = FIX on, no backup = UNDO off' ($ui.FixBtn.IsEnabled -and -not $ui.UndoBtn.IsEnabled)

# ---------- the picture and the look (files next to the window) ----------
$highDir = Join-Path $root 'high'
foreach ($f in 'Picture.ps1', 'Look.ps1', 'scene.hlsl', 'scene.cso', 'letters.hlsl', 'letters.cso', 'fonts\IBMPlexMono-Regular.ttf', 'fonts\IBMPlexMono-Medium.ttf', 'fonts\VT323-Regular.ttf', 'fonts\OFL-IBMPlexMono.txt', 'fonts\OFL-VT323.txt') {
    Assert-True "high: $f is there" (Test-Path (Join-Path $highDir $f))
}
foreach ($f in 'scene.cso', 'letters.cso') {
    $b = [IO.File]::ReadAllBytes((Join-Path $highDir $f))
    Assert-True "high: $f is a small pixel shader (ps_3_0), not a program" ($b.Length -lt 20000 -and $b[0] -eq 0 -and $b[1] -eq 3 -and $b[2] -eq 0xFF -and $b[3] -eq 0xFF)
}
foreach ($f in 'Picture.ps1', 'Look.ps1') {
    $text = [IO.File]::ReadAllText((Join-Path $highDir $f))
    Assert-True "high: $f is plain ASCII" ($text -notmatch '[^\x00-\x7F]')
    Assert-True "high: $f has no download, encoded, hidden or registry commands" ($text -notmatch '(?i)Invoke-Expression|\biex\b|EncodedCommand|FromBase64String|WindowStyle|DownloadString|Invoke-WebRequest|Net\.WebClient|Start-Process|Set-ItemProperty|Remove-Item|Start-BitsTransfer|DllImport')
}
$p = New-Picture -Panel (New-Object Windows.Controls.Grid) -Folder $highDir -Pose { param($P) 0.1, 0.2 }
Assert-True 'picture: starts, or says why not' ($p.Ok -or $p.Error)
$p2 = New-Picture -Panel (New-Object Windows.Controls.Grid) -Folder (Join-Path $root 'not-here') -Pose { param($P) 0.1, 0.2 }
Assert-True 'picture: missing files give a message, not a crash' (-not $p2.Ok -and $p2.Error)
$n = Get-PictureNoise; $px = New-Object 'byte[]' (258 * 258 * 4); $n.CopyPixels($px, 1032, 0)
$at = { param($x, $y, $c) $px[$y * 1032 + $x * 4 + $c] }
Assert-True 'picture: the dots repeat at the edge' ((& $at 0 5 2) -eq (& $at 256 5 2) -and (& $at 257 5 2) -eq (& $at 1 5 2) -and (& $at 9 0 2) -eq (& $at 9 256 2))
Assert-True 'picture: green is red, 37 right and 17 down' ((& $at 11 21 1) -eq (& $at 48 38 2) -and (& $at 230 250 1) -eq (& $at 11 11 2))
# the clock: asleep when you are in another program, awake for news
$lu = @{ Window = (New-Object Windows.Window); Stage = (New-Object Windows.Controls.Grid) }
$l = Start-LookPicture -Ui $lu -Folder $highDir -Pose { param($P) 0.1, 0.2 }
if ($l.Pic.Ok) {
    Set-LookMotion $true 1.0 24
    Assert-True 'clock: runs, slower behind another window' ($l.Timer.IsEnabled -and $l.Slow -and $l.Timer.Interval.TotalMilliseconds -eq 100)
    $l.Away = 19.999; [Threading.Thread]::Sleep(5); Step-Look
    Assert-True 'clock: sleeps after 20 seconds away' ($l.Asleep -and -not $l.Timer.IsEnabled)
    Set-LookGoal @{ Bad = 0 }
    Assert-True 'clock: no news, keeps sleeping' ($l.Asleep)
    Set-LookGoal @{ Bad = 1 }
    Assert-True 'clock: news wakes it for 3 seconds' (-not $l.Asleep -and $l.Timer.IsEnabled -and $l.Away -eq 17)
    Set-LookMotion $false
    Assert-True 'clock: MOTION OFF stops it' (-not $l.Timer.IsEnabled -and -not $l.Run)
}
$script:Look = $null
if ($p.Ok) {
    $p.W = 900; $p.H = 400; $p.Unit = 180; $p.Goal.Bad = 1; $p.Goal.A = 0.5
    Step-Picture $p 0.05
    Assert-True 'picture: moves towards the goal' ($p.Now.Bad -gt 0 -and $p.Now.Bad -lt 1)
    Step-Picture $p 0.05 -Snap
    Assert-True 'picture: jumps to the goal when motion is off' ($p.Now.Bad -eq 1 -and $p.Now.A -eq 0.5)
}

# ---------- antivirus hygiene ----------
foreach ($f in $highPath, $launcher) {
    $text = [IO.File]::ReadAllText($f); $leaf = Split-Path -Leaf $f
    Assert-True "av: $leaf has no encoded commands"  ($text -notmatch '(?i)-EncodedCommand|-enc\s|FromBase64String|Invoke-Expression|\biex\b')
    Assert-True "av: $leaf has no hidden windows"    ($text -notmatch '(?i)WindowStyle\s+Hidden|-w\s+hidden')
    Assert-True "av: $leaf downloads nothing"        ($text -notmatch '(?i)Invoke-WebRequest|Invoke-RestMethod|DownloadString|DownloadFile|Net\.WebClient|Start-BitsTransfer|bitsadmin')
    Assert-True "av: $leaf leaves Defender alone"    ($text -notmatch '(?i)MpPreference|DisableRealtimeMonitoring')
    Assert-True "av: $leaf is plain ASCII"           ($text -notmatch '[^\x00-\x7F]')
}
Assert-True 'av: launcher does not ask for admin' ([IO.File]::ReadAllText($launcher) -notmatch '(?i)RunAs|net session')

Write-Host ''
Write-Host "$script:pass passed, $script:fail failed" -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
