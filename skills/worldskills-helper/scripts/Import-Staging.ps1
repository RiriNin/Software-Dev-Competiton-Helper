<#
.SYNOPSIS
  Loads CSV files RAW into staging tables stg_<file> (every column NVARCHAR(MAX)) - the same result as
  SSMS "Import Flat File" with all column types set to nvarchar(MAX). Dirty values (zero-width chars,
  spaces, bad dates) arrive untouched so they can be cleaned in SQL with INSERT ... SELECT.
.EXAMPLE
  Import-Staging.ps1 -Path C:\...\Resources\PH -Database PHVMngtDB
#>
param(
    [Parameter(Mandatory)] [string]$Path,
    [Parameter(Mandatory)] [string]$Database,
    [string]$Server = '.\SQLEXPRESS'
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName Microsoft.VisualBasic, System.Data
$files = if ((Get-Item $Path).PSIsContainer) { Get-ChildItem $Path -Filter *.csv } else { Get-Item $Path }
$cs = "Server=$Server;Database=$Database;Integrated Security=True"
$con = New-Object System.Data.SqlClient.SqlConnection $cs; $con.Open()
foreach ($f in $files) {
    $table = 'stg_' + ($f.BaseName -replace '[^A-Za-z0-9_]', '_')
    $p = New-Object Microsoft.VisualBasic.FileIO.TextFieldParser($f.FullName, [Text.Encoding]::UTF8)
    $p.SetDelimiters(','); $p.HasFieldsEnclosedInQuotes = $true
    $hdr = $p.ReadFields() | ForEach-Object { ($_ -replace [string][char]0xFEFF, '').Trim() }
    $dt = New-Object System.Data.DataTable
    foreach ($h in $hdr) { [void]$dt.Columns.Add($h, [string]) }
    while (-not $p.EndOfData) {
        $r = $p.ReadFields()
        $row = $dt.NewRow()
        for ($i = 0; $i -lt $hdr.Count; $i++) { $row[$i] = if ($i -lt $r.Count -and $r[$i] -ne '') { $r[$i] } else { [DBNull]::Value } }
        $dt.Rows.Add($row)
    }
    $p.Close()
    $cols = ($hdr | ForEach-Object { "[$_] NVARCHAR(MAX) NULL" }) -join ', '
    $cmd = $con.CreateCommand(); $cmd.CommandText = "IF OBJECT_ID('$table') IS NOT NULL DROP TABLE [$table]; CREATE TABLE [$table] ($cols);"; [void]$cmd.ExecuteNonQuery()
    $bulk = New-Object System.Data.SqlClient.SqlBulkCopy $con; $bulk.DestinationTableName = "[$table]"; $bulk.WriteToServer($dt)
    "$table : $($dt.Rows.Count) rows ($($hdr -join ', '))"
}
$con.Close()
"Now clean + copy with INSERT ... SELECT (see the fixes from Inspect-Csv.ps1), then DROP the stg_ tables."
