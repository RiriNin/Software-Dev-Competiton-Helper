<#
.SYNOPSIS
  Compact schema of a SQL Server database: tables, columns (type, null, PK, identity), FKs, row counts.
.EXAMPLE
  Get-DbSchema.ps1 -Database FoodFestDB
#>
param(
    [Parameter(Mandatory)] [string]$Database,
    [string]$Server = '.\SQLEXPRESS'
)
$ErrorActionPreference = 'Stop'
$q = @"
SET NOCOUNT ON;
SELECT t.name AS T, c.name AS C, ty.name +
  CASE WHEN ty.name IN ('nvarchar','nchar') THEN '(' + IIF(c.max_length=-1,'max',CAST(c.max_length/2 AS varchar)) + ')'
       WHEN ty.name IN ('varchar','char','varbinary') THEN '(' + IIF(c.max_length=-1,'max',CAST(c.max_length AS varchar)) + ')'
       WHEN ty.name IN ('decimal','numeric') THEN '(' + CAST(c.precision AS varchar) + ',' + CAST(c.scale AS varchar) + ')'
       ELSE '' END AS Ty,
  IIF(c.is_nullable=1,'?','') AS N,
  IIF(EXISTS(SELECT 1 FROM sys.index_columns ic JOIN sys.indexes i ON i.object_id=ic.object_id AND i.index_id=ic.index_id
             WHERE i.is_primary_key=1 AND ic.object_id=c.object_id AND ic.column_id=c.column_id),'PK','') AS PK,
  IIF(c.is_identity=1,'ID','') AS Ident,
  ISNULL((SELECT rt.name + '.' + rc.name FROM sys.foreign_key_columns f
          JOIN sys.tables rt ON rt.object_id=f.referenced_object_id
          JOIN sys.columns rc ON rc.object_id=f.referenced_object_id AND rc.column_id=f.referenced_column_id
          WHERE f.parent_object_id=c.object_id AND f.parent_column_id=c.column_id),'') AS FK,
  (SELECT SUM(p.rows) FROM sys.partitions p WHERE p.object_id=t.object_id AND p.index_id IN (0,1)) AS Rows
FROM sys.tables t JOIN sys.columns c ON c.object_id=t.object_id JOIN sys.types ty ON ty.user_type_id=c.user_type_id
WHERE t.name <> 'sysdiagrams' AND t.name <> '__MigrationHistory'
ORDER BY t.name, c.column_id;
"@
$rows = & sqlcmd -S $Server -E -C -d $Database -h -1 -W -s '|' -Q $q
if ($LASTEXITCODE -ne 0) { $rows; exit 1 }

"# $Database schema  (? = nullable, PK, ID = identity, -> FK)"
$cur = ''
foreach ($r in $rows) {
    $f = $r.Split('|')
    if ($f.Count -lt 8) { continue }
    $f = $f | ForEach-Object { $v = $_.Trim(); if ($v -eq 'NULL') { '' } else { $v } }
    if ($f[0] -ne $cur) { $cur = $f[0]; ""; "## $cur ($($f[7]) rows)" }
    $flags = @($f[4], $f[5]) | Where-Object { $_ }
    $line = "- $($f[1]) $($f[2])$($f[3])"
    if ($flags) { $line += ' ' + ($flags -join ' ') }
    if ($f[6]) { $line += " -> $($f[6])" }
    $line
}
