<#
.SYNOPSIS
  WATCH MODE: makes the work visible in the user's running Visual Studio through its automation API (DTE)
  - no mouse, no keystrokes. Tabs switch to the file being worked on, changed lines are typed into the
  editor line by line, the form designer is shown so new controls appear, builds/runs happen inside VS.
  The user should not type in VS while it runs.

.PARAMETER Do  Actions in order, one string separated by |  (paths relative to -Project dir or absolute):
    newform:<Name>                Project -> Add -> Form: empty form files added to the project, shown in the designer
    designer:<Form.cs>            show the form in the designer (tab switches)
    open:<file>                   show the file in code view
    write:<file>=<staged file>    type the changes into the open editor: only the lines that differ from the
                                  staged file are deleted/typed, the view follows the caret, then saved
    add:<file>[@<parent.cs>]      add an existing file to the project (VS updates the .csproj itself, no reload
                                  prompt); @parent nests it, e.g. add:Login.Designer.cs@Login.cs
    build                         build inside VS (Output window), prints errors from the Error List
    run | stop                    start / stop debugging (F5 / Shift+F5)
    wait:<seconds>
  Live designer (real WinForms designer inside VS - VS writes Designer.cs itself). Apply to the form of the
  last designer:/newform: action:
    place:<Type>=<name>[@<parent>]   = double-click <Type> in the Toolbox (Button, TextBox, DataGridView, BindingSource,
                                     Timer, GroupBox, ...); @parent places it inside a panel/groupbox
    set:<name>.<Prop>=<value>        = type the value in the Properties window (control gets selected first).
                                     Values as in the Properties window: Location=40, 60  Size=100, 30
                                     Anchor=Top, Left, Right  Dock=Fill  BackColor=LightBlue  Font=Segoe UI, 10pt
                                     @other = reference a component (DataSource=@productBindingSource)
                                     typeof:<Type> = a type (bindingSource.DataSource=typeof:PHVMngt.Models.Product)
                                     \n in text = new line. Form itself: set:<FormName>.Text=Login - PHVM
    event:<name>.<Event>=<handler>   = double-click the event (lightning tab): creates the handler stub in the .cs
    columns:<grid>=<Prop1,Prop2,...>  = smart tag -> Edit Columns: keep only these (by DataPropertyName), in this order;
                                     then set:<col>.HeaderText=... on e.g. nameDataGridViewTextBoxColumn
    select:<name> | delete:<name>
.PARAMETER Delay  milliseconds per typed line (default 35) - higher = easier to follow
.PARAMETER Pace   milliseconds between live designer steps (default 500)
.EXAMPLE
  Watch-VS.ps1 -Project C:\Comp\App\App -Do "designer:Form1.cs|write:Form1.Designer.cs=C:\stage\Form1.Designer.cs|designer:Form1.cs|write:Form1.cs=C:\stage\Form1.cs|build"
#>
param(
    [Parameter(Mandatory)] [string]$Project,     # folder with the .csproj
    [string[]]$Do,
    [int]$Delay = 35,
    [int]$Pace = 500
)
$ErrorActionPreference = 'Stop'
$VIEW_CODE = '{7651A701-06E5-11D1-8EBD-00A0C90F26EA}'
$VIEW_DESIGNER = '{7651A702-06E5-11D1-8EBD-00A0C90F26EA}'

$dte = $null
foreach ($id in 'VisualStudio.DTE.18.0', 'VisualStudio.DTE.17.0', 'VisualStudio.DTE') {
    try { $dte = [Runtime.InteropServices.Marshal]::GetActiveObject($id); break } catch { }
}
if (-not $dte) { throw 'Visual Studio is not running - open the solution first (Open-InIde.ps1).' }

function Full($f) { if ([IO.Path]::IsPathRooted($f)) { $f } else { Join-Path $Project $f } }
function Item($f) {
    $it = $dte.Solution.FindProjectItem((Full $f))
    if (-not $it) { throw "'$f' is not in the solution (add it first with add:)" }
    $it
}
function Show-Code($f) {
    $path = (Item $f).FileNames(1)
    for ($k = 0; $k -lt 20; $k++) {   # a form that is still loading in the designer needs a moment
        try {
            $w = $dte.ItemOperations.OpenFile($path, $VIEW_CODE); [void]$w.Activate()
            $d = $dte.ActiveDocument
            if ($d -and $d.FullName -eq $path) { return , $d }   # ',' stops PowerShell unrolling the COM object
        } catch { }
        Start-Sleep -Milliseconds 500
    }
    throw "could not open $f in code view"
}
function Get-Lines($td) {
    $all = $td.StartPoint.CreateEditPoint().GetText($td.EndPoint)
    , ($all -split "`r?`n")
}

# ---- live designer: commands are batched and run INSIDE VS (Package Manager Console host) by vs-designer-runner.ps1
$script:form = $null
$script:batch = New-Object System.Collections.ArrayList
$tmp = Join-Path $env:TEMP 'wsh-designer'; New-Item -ItemType Directory -Force $tmp | Out-Null
$script:pmcReady = $false
function Send-Pmc([string]$text) {
    for ($k = 0; $k -lt 60; $k++) { try { $dte.ExecuteCommand('View.PackageManagerConsole', $text); return $true } catch { Start-Sleep 1 } }   # VS busy -> retry
    $false
}
function Ensure-Pmc {
    # On a freshly started VS the Package Manager Console needs time to load NuGet; commands sent before it
    # is ready are silently dropped. Ping it until it answers, then send the real commands.
    if ($script:pmcReady) { return }
    $probe = Join-Path $tmp 'ready.txt'
    for ($round = 0; $round -lt 12 -and -not $script:pmcReady; $round++) {
        Remove-Item $probe -ErrorAction SilentlyContinue
        if (-not (Send-Pmc "Set-Content -Path '$probe' -Value ok")) { continue }
        for ($k = 0; $k -lt 10 -and -not (Test-Path $probe); $k++) { Start-Sleep 1 }
        $script:pmcReady = Test-Path $probe
    }
    if (-not $script:pmcReady) { throw 'the Package Manager Console in Visual Studio did not start (Tools > NuGet Package Manager must be installed)' }
}
function Flush-Designer {
    if ($script:batch.Count -eq 0) { return }
    try {
        if (-not $script:form) { throw 'designer actions need a form first (designer:<Form.cs> or newform:<Name>)' }
        Ensure-Pmc
        $T = [char]9
        $lines = @("form$T$($script:form)", 'props') + $script:batch + @('save')
        $cmd = Join-Path $tmp 'cmd.txt'; $out = Join-Path $tmp 'out.txt'
        [IO.File]::WriteAllLines($cmd, [string[]]$lines); Remove-Item $out -ErrorAction SilentlyContinue
        $runner = Join-Path $PSScriptRoot 'vs-designer-runner.ps1'
        if (-not (Send-Pmc "`$wshCmd='$cmd'; `$wshOut='$out'; Invoke-Expression ([IO.File]::ReadAllText('$runner'))")) { throw 'Visual Studio did not accept the command (busy for 60s)' }
        $limit = 30 + $script:batch.Count * ([Math]::Max($Pace, 200) / 1000 + 2)
        for ($k = 0; $k -lt $limit -and -not (Test-Path $out); $k++) { Start-Sleep 1 }
        if (-not (Test-Path $out)) { throw 'no answer from inside Visual Studio (open View > Other Windows > Package Manager Console to see why)' }
        Get-Content $out | Where-Object { $_ -ne 'DONE' } | ForEach-Object { "  $_" }
    } finally { $script:batch.Clear() }   # never retry a failed batch in the next step
}
function Add-Designer([string[]]$parts) {
    $T = [char]9
    [void]$script:batch.Add(($parts -join $T))
    if ($Pace -gt 0) { [void]$script:batch.Add("sleep$T$Pace") }
}

$Do = @($Do | ForEach-Object { $_ -split '\|' } | Where-Object { $_ })
[void]$dte.MainWindow.Activate()
foreach ($a in $Do) {
    $verb, $arg = $a.Split(':', 2)
    try {
        if ($verb -in 'place', 'set', 'event', 'select', 'delete', 'columns') {
            switch ($verb) {
                'place'  { $type, $rest = $arg.Split('=', 2); $name, $parent = "$rest".Split('@', 2); Add-Designer @('place', $type, $name, "$parent") }
                'set'    { $lhs, $val = $arg.Split('=', 2); $n, $prop = $lhs.Split('.', 2); Add-Designer @('set', $n, $prop, $val) }
                'event'  { $lhs, $hd = $arg.Split('=', 2); $n, $ev = $lhs.Split('.', 2); Add-Designer @('event', $n, $ev, $hd) }
                'select' { Add-Designer @('select', $arg) }
                'delete' { Add-Designer @('delete', $arg) }
                'columns' { $g, $keep = $arg.Split('=', 2); Add-Designer @('columns', $g, $keep) }
            }
            continue
        }
        Flush-Designer
        switch ($verb) {
            'designer' {
                $w = (Item $arg).Open($VIEW_DESIGNER); [void]$w.Activate()
                $script:form = (Item $arg).FileNames(1)
                Start-Sleep -Milliseconds 1200
                "designer: $arg"
            }
            'open' { [void](Show-Code $arg); "open: $arg" }
            'write' {
                $target, $src = $arg.Split('=', 2)
                $new = ([IO.File]::ReadAllText($src).TrimEnd("`r", "`n")) -split "`r?`n"
                $doc = @(Show-Code $target)[-1]
                $td = $doc.Object('TextDocument')
                $old = Get-Lines $td
                while ($old.Count -gt 0 -and $old[-1] -eq '') { $old = $old[0..($old.Count - 2)] }
                # same lines at the top and bottom are kept; only the middle is retyped
                $i = 0; while ($i -lt $old.Count -and $i -lt $new.Count -and $old[$i] -eq $new[$i]) { $i++ }
                $j = 0; while ($j -lt ($old.Count - $i) -and $j -lt ($new.Count - $i) -and $old[$old.Count - 1 - $j] -eq $new[$new.Count - 1 - $j]) { $j++ }
                $delFrom = $i + 1; $delTo = $old.Count - $j     # 1-based old lines to remove
                $ins = if ($new.Count - $j -gt $i) { $new[$i..($new.Count - $j - 1)] } else { @() }
                if ($delTo -lt $delFrom -and $ins.Count -eq 0) { "write ${target}: no changes"; break }

                $ep = $td.StartPoint.CreateEditPoint(); $ep.MoveToLineAndOffset($delFrom, 1)
                if ($delTo -ge $delFrom) {
                    $end = $td.StartPoint.CreateEditPoint()
                    if ($delTo + 1 -le $old.Count -or $j -gt 0) { $end.MoveToLineAndOffset($delTo + 1, 1) } else { $end.EndOfDocument() }
                    $ep.Delete($end)
                }
                $atEnd = ($j -eq 0 -and $delFrom -gt $old.Count)
                if ($atEnd -and $i -gt 0) { $ep.EndOfDocument(); $ep.Insert("`r`n") }
                foreach ($line in $ins) {
                    $ep.Insert($line + "`r`n")
                    $td.Selection.MoveToLineAndOffset([Math]::Max(1, $ep.Line - 1), 1)
                    if ($Delay) { Start-Sleep -Milliseconds $Delay }
                }
                $doc.Save() | Out-Null
                "write ${target}: -$([Math]::Max(0, $delTo - $delFrom + 1)) +$($ins.Count) lines (at line $delFrom), saved"
            }
            'newform' {
                # = Project -> Add -> Form (Windows Forms): empty form files, added to the project, shown in the designer
                $name = $arg
                if (Test-Path (Full "$name.cs")) { throw "$name.cs already exists" }
                $ns = ([regex]::Match([IO.File]::ReadAllText((Get-ChildItem $Project -Filter *.csproj | Select-Object -First 1).FullName), '<RootNamespace>([^<]+)')).Groups[1].Value
                $tpl = Join-Path (Split-Path $PSScriptRoot) 'templates\winforms-ef6\__NAME__'
                $enc = New-Object Text.UTF8Encoding $true
                $d = [IO.File]::ReadAllText("$tpl\Form1.Designer.cs").Replace('__NAME__', $ns).Replace('partial class Form1', "partial class $name").Replace('this.Name = "Form1";', "this.Name = `"$name`";").Replace("this.Text = `"$ns`";", "this.Text = `"$name`";")
                $d = [regex]::Replace($d, '\s*this\.Load \+= new System\.EventHandler\(this\.Form1_Load\);', '')
                [IO.File]::WriteAllText((Full "$name.Designer.cs"), $d, $enc)
                $c = "using System;`r`nusing System.Collections.Generic;`r`nusing System.ComponentModel;`r`nusing System.Data;`r`nusing System.Drawing;`r`nusing System.Linq;`r`nusing System.Text;`r`nusing System.Threading.Tasks;`r`nusing System.Windows.Forms;`r`n`r`nnamespace $ns`r`n{`r`n    public partial class $name : Form`r`n    {`r`n        public $name()`r`n        {`r`n            InitializeComponent();`r`n        }`r`n    }`r`n}`r`n"
                [IO.File]::WriteAllText((Full "$name.cs"), $c, $enc)
                Copy-Item "$tpl\Form1.resx" (Full "$name.resx")
                $proj = $dte.Solution.Projects | Where-Object { $_.FullName -and (Split-Path $_.FullName) -eq $Project.TrimEnd('\') } | Select-Object -First 1
                if (-not $proj) { $proj = $dte.Solution.Projects.Item(1) }
                [void]$proj.ProjectItems.AddFromFile((Full "$name.cs"))   # VS nests Designer.cs + resx itself
                $proj.Save()
                $w = (Item "$name.cs").Open($VIEW_DESIGNER); [void]$w.Activate(); Start-Sleep -Milliseconds 1500; $script:form = Full "$name.cs"
                "newform: $name (empty form in the designer)"
            }
            'add' {
                $file, $parent = $arg.Split('@', 2)
                $path = Full $file
                if (-not (Test-Path $path)) { throw "$path does not exist on disk" }
                if ($dte.Solution.FindProjectItem($path)) { "add: $file already in project"; break }
                if ($parent) { [void](Item $parent).ProjectItems.AddFromFile($path) }
                else {
                    $proj = $dte.Solution.Projects | Where-Object { $_.FullName -and (Split-Path $_.FullName) -eq $Project.TrimEnd('\') } | Select-Object -First 1
                    if (-not $proj) { $proj = $dte.Solution.Projects.Item(1) }
                    [void]$proj.ProjectItems.AddFromFile($path)
                }
                $dte.Solution.Projects | ForEach-Object { try { $_.Save() } catch { } }
                "add: $file$(if ($parent) { " (under $parent)" })"
            }
            'build' {
                $dte.ExecuteCommand('View.Output')
                $dte.Documents.SaveAll()
                $dte.Solution.SolutionBuild.Build($true)
                $failed = $dte.Solution.SolutionBuild.LastBuildInfo
                if ($failed -eq 0) { 'build: OK' }
                else {
                    "build: FAILED ($failed project(s))"
                    $dte.ExecuteCommand('View.ErrorList')
                    $errs = $dte.ToolWindows.ErrorList.ErrorItems
                    for ($k = 1; $k -le [Math]::Min($errs.Count, 15); $k++) { $e = $errs.Item($k); "  $([IO.Path]::GetFileName($e.FileName))($($e.Line)): $($e.Description)" }
                }
            }
            'run' { $dte.Debugger.Go($false); 'run: started (F5)' }
            'stop' { if ($dte.Debugger.CurrentMode -ne 1) { $dte.Debugger.Stop($true) }; 'stop: done' }
            'wait' { Start-Sleep -Seconds ([double]$arg) }
            default { "unknown action '$a'" }
        }
    } catch { "ERROR ${a} (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" }
}
try { Flush-Designer } catch { "ERROR designer: $($_.Exception.Message)" }
