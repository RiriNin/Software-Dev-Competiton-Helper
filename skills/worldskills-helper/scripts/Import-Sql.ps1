<#
.SYNOPSIS
  Runs a TP MSSQL script against .\SQLEXPRESS (Windows auth). Skips if the database already exists.
.EXAMPLE
  Import-Sql.ps1 -SqlFile "C:\...\mssql.sql"
  Import-Sql.ps1 -SqlFile x.sql -Database MyDb -Force     # drop + recreate
#>
param(
    [Parameter(Mandatory)] [string]$SqlFile,
    [string]$Database,
    [string]$Server = '.\SQLEXPRESS',
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
$text = [IO.File]::ReadAllText((Resolve-Path $SqlFile))
if (-not $Database) {
    $m = [regex]::Match($text, '(?im)^\s*CREATE\s+DATABASE\s+(?:IF\s+NOT\s+EXISTS\s+)?\[?(\w+)')
    if (-not $m.Success) { $m = [regex]::Match($text, '(?im)^\s*USE\s+\[?(?!master\b)(\w+)') }
    if ($m.Success) { $Database = $m.Groups[1].Value }
}
if (-not $Database) { throw "No CREATE DATABASE/USE in the script - pass -Database <name>." }

$exists = (& sqlcmd -S $Server -E -C -h -1 -W -Q "SET NOCOUNT ON; SELECT COUNT(*) FROM sys.databases WHERE name = N'$Database'").Trim()
if ($exists -eq '1' -and -not $Force) {
    "Database '$Database' already exists on $Server - skipped (use -Force to drop and re-import)."
    exit 0
}
if ($exists -eq '1' -and $Force) {
    & sqlcmd -S $Server -E -C -b -Q "ALTER DATABASE [$Database] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$Database];" | Out-Null
    "Dropped $Database."
}

# Script without CREATE DATABASE -> create it and run inside it
$runDb = 'master'
if ($text -notmatch '(?i)CREATE\s+DATABASE') {
    & sqlcmd -S $Server -E -C -b -Q "CREATE DATABASE [$Database]" | Out-Null
    $runDb = $Database
}
$out = & sqlcmd -S $Server -E -C -b -d $runDb -i (Resolve-Path $SqlFile) -I 2>&1
$errors = $out | Where-Object { $_ -match '^Msg \d+' }
if ($LASTEXITCODE -ne 0 -or $errors) {
    "Import finished WITH ERRORS (first 10):"
    $out | Select-String -Pattern '^Msg \d+' -Context 0,1 | Select-Object -First 10 | ForEach-Object { $_.ToString() }
    exit 1
}
"Imported $SqlFile into [$Database] on $Server."
& sqlcmd -S $Server -E -C -d $Database -h -1 -W -Q "SET NOCOUNT ON; SELECT t.name + ': ' + CAST(SUM(p.rows) AS varchar) FROM sys.tables t JOIN sys.partitions p ON p.object_id=t.object_id AND p.index_id IN (0,1) GROUP BY t.name ORDER BY t.name"
