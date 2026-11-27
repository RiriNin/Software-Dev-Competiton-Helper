<#
.SYNOPSIS
  Brings a file/solution/project up in the visible IDE so the user can watch.
  - .sln/.slnx -> opens Visual Studio with it (or focuses the running one)
  - .cs/.xaml/... -> opens the file in the running Visual Studio (`devenv /edit`)
    A WinForms form file (X.cs) opens with its default editor (designer when the solution is loaded).
  - Android: -Ide studio, Path = project dir or a .kt file -> Android Studio
.EXAMPLE
  Open-InIde.ps1 -Path C:\Comp\App\App.slnx
  Open-InIde.ps1 -Path C:\Comp\App\App\Form1.cs
  Open-InIde.ps1 -Path C:\Comp\Mobile\app\src\main\java\com\example\mobile\MainActivity.kt -Ide studio
#>
param(
    [Parameter(Mandatory)] [string]$Path,
    [ValidateSet('auto', 'vs', 'studio')] [string]$Ide = 'auto',
    [int]$Line = 0
)
$ErrorActionPreference = 'Stop'
$p = (Resolve-Path $Path).Path
if ($Ide -eq 'auto') {
    $Ide = if ($p -match '\.(kt|kts|xml|gradle|java)$' -or (Test-Path (Join-Path $p 'gradlew.bat'))) { 'studio' } else { 'vs' }
}

if ($Ide -eq 'studio') {
    $studio = 'C:\Program Files\Android\Android Studio\bin\studio64.exe'
    if (-not (Test-Path $studio)) { throw "Android Studio not found at $studio" }
    $al = @()
    if ($Line -gt 0) { $al += '--line', $Line }
    $al += "`"$p`""
    Start-Process $studio -ArgumentList $al
    "Android Studio: $p"
    return
}

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$devenv = & $vswhere -latest -property productPath
if (-not $devenv) { throw 'Visual Studio not found.' }
$running = Get-Process devenv -ErrorAction SilentlyContinue

if ($p -match '\.(sln|slnx|csproj)$') {
    $already = $running | Where-Object { $_.MainWindowTitle -like "*$([IO.Path]::GetFileNameWithoutExtension($p))*" }
    if ($already) { "Visual Studio already has $([IO.Path]::GetFileName($p)) open."; return }
    Start-Process $devenv -ArgumentList "`"$p`""
    "Visual Studio starting with $p (wait ~15s before the first screenshot)."
    return
}

if (-not $running) { throw 'Visual Studio is not running - open the solution first (Open-InIde.ps1 -Path <slnx>).' }
# /edit reuses the running instance. For forms, the default editor is the designer.
$target = $p
$a = "/edit `"$target`""
Start-Process $devenv -ArgumentList $a
"VS: opened $([IO.Path]::GetFileName($target))$(if ($Line) { " (go to line $Line with Ctrl+G)" })"
