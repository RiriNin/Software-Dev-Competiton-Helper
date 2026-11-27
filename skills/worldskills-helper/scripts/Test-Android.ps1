<#
.SYNOPSIS
  Pure-code Android tester over adb (from the local SDK - nothing to install). Never touches the
  user's mouse/keyboard; the emulator can run with no window at all (-Headless).
  Screen content comes back as compact text from uiautomator (Compose text, content descriptions,
  editable fields, clickable items with their centers).

.PARAMETER Do  Actions in order, one string separated by |  (or several arguments):
    boot[:<avd>]              start an emulator (first AVD if none given) and wait until booted
    install:<apk>             install/replace an APK
    launch:<package>          start the app (e.g. com.example.mobilefood)
    screen                    dump the current screen as text
    tap:<text>                tap the element whose text/content-desc equals (or contains) <text>
    tapxy:<x>,<y>             tap coordinates
    type:<field text|#n>=<s>  tap a field (by its text/hint, or the n-th edit field #1, #2) and type <s>
    key:<BACK|ENTER|HOME>     press a key
    wait:<seconds>
    shot:<file.png>           save a screenshot PNG (only when layout must be checked)
    logcat                    last crash/exception lines for the app (FATAL / AndroidRuntime)
    stop:<package>            force-stop the app
    kill                      shut down the emulator
.EXAMPLE
  Test-Android.ps1 -Headless -Do "boot|install:C:\App\app\build\outputs\apk\debug\app-debug.apk|launch:com.example.app|screen"
  Test-Android.ps1 -Do "type:#1=Admin|type:#2=Admin123|tap:LOGIN|wait:2|screen"
#>
param(
    [string[]]$Do = @('screen'),
    [switch]$Headless,
    [string]$Serial
)
$ErrorActionPreference = 'Stop'
$sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
$adbExe = Join-Path $sdk 'platform-tools\adb.exe'
$emuExe = Join-Path $sdk 'emulator\emulator.exe'
if (-not (Test-Path $adbExe)) { throw "adb not found at $adbExe" }
$tmp = Join-Path $env:TEMP 'wsh-android'; New-Item -ItemType Directory -Force $tmp | Out-Null
$script:lastPkg = $null

function Adb {
    $a = @(); if ($script:Serial) { $a += '-s', $script:Serial }
    $ErrorActionPreference = 'Continue'
    $out = & $adbExe @a @args 2>&1 | ForEach-Object { "$_" }
    $out
}
function Get-Serial { (& $adbExe devices) | Select-String -Pattern '^(\S+)\s+device$' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Select-Object -First 1 }

function Dump-Nodes {
    for ($i = 0; $i -lt 5; $i++) {
        $r = Adb shell uiautomator dump /sdcard/wsh.xml
        if ($r -match 'dumped to') { break }
        Start-Sleep -Milliseconds 800
    }
    if ($r -notmatch 'dumped to') { throw "screen not readable yet: $r" }
    $local = Join-Path $tmp 'ui.xml'
    Adb pull /sdcard/wsh.xml $local | Out-Null
    [xml]$x = Get-Content $local -Raw -Encoding UTF8
    $x.SelectNodes('//node') | ForEach-Object {
        $b = [regex]::Match($_.bounds, '\[(\d+),(\d+)\]\[(\d+),(\d+)\]')
        [pscustomobject]@{
            Text = $_.text; Desc = $_.'content-desc'; Cls = ($_.class -replace '^.*\.', ''); Id = ($_.'resource-id' -replace '^.*/', '')
            Click = $_.clickable -eq 'true'; Edit = $_.class -match 'EditText'; Enabled = $_.enabled -eq 'true'
            Focused = $_.focused -eq 'true'; Checked = $_.checked -eq 'true'; Checkable = $_.checkable -eq 'true'
            X = [int](([int]$b.Groups[1].Value + [int]$b.Groups[3].Value) / 2); Y = [int](([int]$b.Groups[2].Value + [int]$b.Groups[4].Value) / 2)
        }
    }
}
function Find-Node($nodes, $key) {
    $n = $nodes | Where-Object { $_.Text -eq $key -or $_.Desc -eq $key } | Select-Object -First 1
    if (-not $n) { $n = $nodes | Where-Object { ($_.Text -and $_.Text -like "*$key*") -or ($_.Desc -and $_.Desc -like "*$key*") } | Select-Object -First 1 }
    $n
}
function Escape-Input([string]$s) {
    # adb input text: spaces as %s, escape shell specials
    ($s -replace '([\\"''`$&|;<>()!*?#~])', '\$1') -replace ' ', '%s'
}

if (-not $Serial) { $Serial = Get-Serial }
$Do = @($Do | ForEach-Object { $_ -split '\|' } | Where-Object { $_ })
foreach ($a in $Do) {
    $verb, $arg = $a.Split(':', 2)
    try {
        switch ($verb) {
            'boot' {
                if ($Serial) { "boot: device already running ($Serial)"; break }
                $avd = if ($arg) { $arg } else { (& $emuExe -list-avds | Select-Object -First 1) }
                $eargs = @('-avd', $avd, '-no-audio', '-no-boot-anim', '-no-snapshot-save')
                if ($Headless) { $eargs += '-no-window' }
                Start-Process $emuExe -ArgumentList $eargs -WindowStyle Hidden | Out-Null
                & $adbExe wait-for-device | Out-Null
                $Serial = Get-Serial
                for ($i = 0; $i -lt 120; $i++) {
                    if ((Adb shell getprop sys.boot_completed) -match '1') { break }
                    Start-Sleep 2
                }
                Adb shell settings put global window_animation_scale 0 | Out-Null
                Adb shell settings put global transition_animation_scale 0 | Out-Null
                Adb shell settings put global animator_duration_scale 0 | Out-Null
                Adb shell input keyevent 82 | Out-Null   # unlock
                "boot: $avd ready ($Serial$(if ($Headless) { ', no window' }))"
            }
            'install' {
                $r = Adb install -r -t $arg
                "install: $(($r | Select-Object -Last 1))"
            }
            'launch' {
                $script:lastPkg = $arg
                $r = Adb shell monkey -p $arg -c android.intent.category.LAUNCHER 1
                Start-Sleep 2
                "launch ${arg}: $(if ($r -match 'Events injected: 1') { 'ok' } else { $r -join ' ' })"
            }
            'screen' {
                $nodes = @(Dump-Nodes)
                $act = (Adb shell dumpsys activity activities | Select-String 'mResumedActivity|topResumedActivity' | Select-Object -First 1)
                "screen$(if ($act) { ' (' + ($act.ToString().Trim() -replace '^.*\{\S+ \S+ ', '' -replace '\s.*$', '') + ')' }):"
                $e = 0
                # a clickable container (Button) carries no text; its label is a child at the same center
                $tapAt = @{}
                foreach ($n in $nodes) { if ($n.Click -and -not $n.Edit) { $tapAt["$($n.X),$($n.Y)"] = $true } }
                foreach ($n in $nodes) {
                    $label = @($n.Text, $n.Desc) | Where-Object { $_ } | Select-Object -Unique
                    if ($n.Click -and -not $n.Edit -and -not $label) { continue }
                    if (-not $n.Click -and $label -and $tapAt.ContainsKey("$($n.X),$($n.Y)")) { $n.Click = $true }
                    if ($n.Edit) { $e++; "  [edit #$e] '$($n.Text)'$(if ($n.Focused) { ' (focused)' }) @$($n.X),$($n.Y)"; continue }
                    if (-not $label -and -not $n.Click) { continue }
                    $kind = if ($n.Checkable) { "[check $(if ($n.Checked) {'x'} else {' '})]" } elseif ($n.Click) { '[tap]' } else { '' }
                    $dis = if (-not $n.Enabled) { ' (disabled)' } else { '' }
                    $txt = if ($label) { "'$($label -join ' / ')'" } else { '(no text)' }
                    "  $(if ($kind) { "$kind " })$txt$dis @$($n.X),$($n.Y)"
                }
            }
            'tap' {
                $n = Find-Node @(Dump-Nodes) $arg
                if (-not $n) { throw "nothing with text '$arg' on screen (use screen)" }
                Adb shell input tap $n.X $n.Y | Out-Null; Start-Sleep -Milliseconds 700
                "tap '$arg' @$($n.X),$($n.Y)"
            }
            'tapxy' { $x, $y = $arg.Split(','); Adb shell input tap $x $y | Out-Null; "tap @$x,$y" }
            'type' {
                $field, $val = $arg.Split('=', 2)
                $nodes = @(Dump-Nodes)
                $edits = @($nodes | Where-Object Edit)
                $n = if ($field -match '^#(\d+)$') { $edits[[int]$Matches[1] - 1] } else { Find-Node $edits $field }
                if (-not $n) { $n = Find-Node $nodes $field }   # label/hint inside the field
                if (-not $n) { throw "field '$field' not found ($($edits.Count) edit fields on screen)" }
                Adb shell input tap $n.X $n.Y | Out-Null; Start-Sleep -Milliseconds 400
                Adb shell input keyevent KEYCODE_MOVE_END | Out-Null
                Adb shell input text (Escape-Input $val) | Out-Null
                "type '$field': '$val'"
            }
            'key' { Adb shell input keyevent "KEYCODE_$($arg.ToUpper())" | Out-Null; "key $arg" }
            'wait' { Start-Sleep -Seconds ([double]$arg) }
            'shot' {
                $p = [IO.Path]::GetFullPath($arg)
                $psi = New-Object Diagnostics.ProcessStartInfo $adbExe, "$(if ($Serial) { "-s $Serial " })exec-out screencap -p"
                $psi.RedirectStandardOutput = $true; $psi.UseShellExecute = $false
                $pr = [Diagnostics.Process]::Start($psi); $fs = [IO.File]::Create($p)
                $pr.StandardOutput.BaseStream.CopyTo($fs); $fs.Close(); $pr.WaitForExit()
                "shot -> $p"
            }
            'logcat' {
                $l = Adb logcat -d -t 400 '*:E'
                $crash = $l | Where-Object { $_ -match 'FATAL|AndroidRuntime|Exception|Caused by' } | Select-Object -Last 15
                if ($crash) { 'logcat errors:'; $crash | ForEach-Object { '  ' + ($_ -replace '^\S+\s+\S+\s+\d+\s+\d+\s+\w\s+', '') } } else { 'logcat: no errors' }
            }
            'stop' { Adb shell am force-stop $arg | Out-Null; "stopped $arg" }
            'kill' { Adb emu kill | Out-Null; 'emulator shut down' }
            default { "unknown action '$a'" }
        }
    } catch { "ERROR ${a}: $($_.Exception.Message)" }
}
