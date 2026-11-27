<#
.SYNOPSIS
  Compact inventory of a WorldSkills test-project resources folder (markdown to stdout).
.EXAMPLE
  Analyze-Resources.ps1 -Path "C:\...\Resources\PH"
#>
param(
    [Parameter(Mandatory)] [string]$Path,
    [string]$Server = '.\SQLEXPRESS',
    [int]$MaxFiles = 60
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path $Path).Path.TrimEnd('\')
Add-Type -AssemblyName System.Drawing

function Rel($p) { if ($p -eq $root) { '.' } else { $p.Substring($root.Length).TrimStart('\') } }

$files = Get-ChildItem $root -Recurse -File |
    Where-Object { $_.FullName -notmatch '\\(bin|obj|node_modules|\.git|\.vs)\\' -and $_.FullName -notmatch '_files\\' }

"# Resource inventory: $root"
""
"| Type | Count |"
"|---|---|"
$files | Group-Object { $_.Extension.ToLower() } | Sort-Object Count -Descending |
    ForEach-Object { "| $($_.Name) | $($_.Count) |" }

# --- Documents
$docs = $files | Where-Object { $_.Extension -match '^\.(pdf|docx?|xlsx?|txt|md|html?)$' }
if ($docs) {
    ""
    "## Documents (read the PDFs yourself - usually scanned)"
    foreach ($d in $docs) { "- $(Rel $d.FullName)  ($([math]::Round($d.Length/1KB))KB)" }
}

# --- Archives / executables
$bins = $files | Where-Object { $_.Extension -match '^\.(zip|exe|jar|apk)$' }
if ($bins) {
    ""
    "## Archives / executables (provided servers, APIs, proxies)"
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    foreach ($b in $bins) {
        $line = "- $(Rel $b.FullName)  ($([math]::Round($b.Length/1KB))KB)"
        if ($b.Extension -eq '.zip') {
            try {
                $z = [IO.Compression.ZipFile]::OpenRead($b.FullName)
                $names = $z.Entries | Select-Object -First 8 -ExpandProperty FullName
                $line += " -> $($z.Entries.Count) entries: " + ($names -join ', ')
                $z.Dispose()
            } catch { }
        }
        $line
    }
}

# --- CSV
$hiddenRx = '[' + [char]0x200B + '-' + [char]0x200F + [char]0xFEFF + [char]0x00A0 + ']'
$csvs = $files | Where-Object { $_.Extension -eq '.csv' }
function Vis($s) { [regex]::Replace($s, $hiddenRx, { param($m) '<U+{0:X4}>' -f [int][char]$m.Value }) }
if ($csvs) {
    ""
    "## CSV files"
    foreach ($c in $csvs) {
        $lines = [IO.File]::ReadAllLines($c.FullName)
        $blank = @($lines | Where-Object { $_ -match '^\s*,*\s*$' }).Count
        $hidden = @($lines | Where-Object { $_ -match $hiddenRx }).Count
        $warn = if ($hidden) { " - WARNING: $hidden rows contain invisible chars (zero-width/nbsp) -> strip before parsing" } else { '' }
        "### $(Rel $c.FullName)  ($($lines.Count - 1) data rows, $blank blank lines)$warn"
        "- header: ``$($lines[0])``"
        if ($lines.Count -gt 1) { "- row 1:  ``$(Vis $lines[1])``" }
        if ($lines.Count -gt 2) { "- last:   ``$(Vis $lines[-1])``" }
    }
}

# --- SQL
$sqls = $files | Where-Object { $_.Extension -eq '.sql' }
if ($sqls) {
    ""
    "## SQL scripts"
    $dbExisting = @()
    try { $dbExisting = (& sqlcmd -S $Server -E -C -h -1 -W -Q "SET NOCOUNT ON; SELECT name FROM sys.databases" 2>$null) | ForEach-Object { $_.Trim() } } catch { }
    foreach ($s in $sqls) {
        $text = [IO.File]::ReadAllText($s.FullName)
        $isMy = $s.Name -match 'mysql' -or $text -match 'ENGINE\s*=|AUTO_INCREMENT'
        $m = [regex]::Match($text, '(?im)^\s*CREATE\s+DATABASE\s+(?:IF\s+NOT\s+EXISTS\s+)?[\[`]?(\w+)')
        if (-not $m.Success) { $m = [regex]::Match($text, '(?im)^\s*USE\s+[\[`]?(?!master\b)(\w+)') }
        $db = if ($m.Success) { $m.Groups[1].Value } else { '' }
        $tables = [regex]::Matches($text, '(?i)CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(?:\[?\w+\]?\.)?[\[`"]?(\w+)') |
            ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique
        $inserts = [regex]::Matches($text, '(?i)INSERT\s+INTO').Count
        $exists = if ($db -and ($dbExisting -contains $db)) { 'EXISTS on ' + $Server }
                  elseif ($db) { 'not imported yet' }
                  else { '(no CREATE DATABASE/USE - pass -Database to Import-Sql.ps1)' }
        "### $(Rel $s.FullName)  $(if ($isMy) {'(MySQL - ignore, use the MSSQL one)'} else {'(MSSQL)'})"
        "- database: **$db** $exists"
        "- tables ($(@($tables).Count)): $($tables -join ', ')"
        "- INSERT statements: $inserts"
    }
}

# --- Images
$imgs = $files | Where-Object { $_.Extension -match '^\.(png|jpe?g|gif|bmp|ico|svg|webp)$' }
if ($imgs) {
    ""
    "## Images ($(@($imgs).Count))"
    $imgs | Group-Object DirectoryName | ForEach-Object {
        "### $(Rel $_.Name)"
        $shown = 0
        foreach ($i in $_.Group) {
            if ($shown -ge $MaxFiles) { "- ... $($_.Group.Count - $shown) more"; break }
            $dim = ''
            if ($i.Extension -notmatch 'svg|webp') {
                try { $im = [Drawing.Image]::FromFile($i.FullName); $dim = "$($im.Width)x$($im.Height)"; $im.Dispose() } catch { }
            }
            $bad = if ($i.BaseName -cmatch '[^a-z0-9_]') { ' (rename for Android drawable)' } else { '' }
            "- $($i.Name) $dim$bad"
            $shown++
        }
    }
}

# --- Existing code projects inside resources
$projs = $files | Where-Object { $_.Extension -match '^\.(sln|slnx|csproj)$' -or $_.Name -eq 'settings.gradle.kts' -or $_.Name -eq 'package.json' }
if ($projs) {
    ""
    "## Code projects found"
    foreach ($p in $projs) { "- $(Rel $p.FullName)" }
}
