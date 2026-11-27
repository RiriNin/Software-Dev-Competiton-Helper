<#
.SYNOPSIS
  Generates EF6 "Code First from database" classes (same shape as the VS wizard: Model1 + one class
  per table, Country1-style navigation names, fluent FK config) from a live SQL Server database.
  Optionally adds the files to a classic .csproj and the connection string to App.config.
.EXAMPLE
  New-Ef6Model.ps1 -Database WSA2025_SG -ProjectDir C:\x\Singapore\Singapore -Namespace Singapore.Models
#>
param(
    [Parameter(Mandatory)] [string]$Database,
    [Parameter(Mandatory)] [string]$ProjectDir,
    [Parameter(Mandatory)] [string]$Namespace,
    [string]$Folder = 'Models',
    [string]$ContextName = 'Model1',
    [string]$Server = '.\SQLEXPRESS',
    [string]$Only = '',          # comma list to limit; empty = all
    [switch]$NoProjectUpdate
)
$ErrorActionPreference = 'Stop'

function Q($sql) {
    $r = & sqlcmd -S $Server -E -C -d $Database -h -1 -W -s '|' -Q "SET NOCOUNT ON; $sql"
    if ($LASTEXITCODE -ne 0) { throw ($r -join "`n") }
    $r | Where-Object { $_ -and $_.Trim() } | ForEach-Object { , ($_.Split('|') | ForEach-Object { $_.Trim() }) }
}

function Singular([string]$n) {
    if ($n -match 'ies$') { return $n -replace 'ies$', 'y' }
    if ($n -match '(ss|us)$') { return ($n -replace 's$', '') }    # wizard: RegistrationStatus -> RegistrationStatu
    if ($n -match '(x|ch|sh)es$') { return $n -replace 'es$', '' }
    if ($n -match 's$') { return $n -replace 's$', '' }
    return $n
}
function Plural([string]$n) {
    if ($n -match '[^aeiou]y$') { return $n -replace 'y$', 'ies' }
    if ($n -match '(s|x|z|ch|sh|o)$') { return $n + 'es' }
    return $n + 's'
}
function Clean([string]$n) { $c = ($n -replace '[^A-Za-z0-9_]', '_'); if ($c -match '^\d') { $c = '_' + $c }; $c }

# ---------- read schema
$cols = Q @"
SELECT t.name, c.name, ty.name, c.max_length, c.precision, c.scale, c.is_nullable, c.is_identity,
  IIF(EXISTS(SELECT 1 FROM sys.index_columns ic JOIN sys.indexes i ON i.object_id=ic.object_id AND i.index_id=ic.index_id
     WHERE i.is_primary_key=1 AND ic.object_id=c.object_id AND ic.column_id=c.column_id),1,0),
  ISNULL((SELECT ic.key_ordinal FROM sys.index_columns ic JOIN sys.indexes i ON i.object_id=ic.object_id AND i.index_id=ic.index_id
     WHERE i.is_primary_key=1 AND ic.object_id=c.object_id AND ic.column_id=c.column_id),0), c.column_id
FROM sys.tables t JOIN sys.columns c ON c.object_id=t.object_id JOIN sys.types ty ON ty.user_type_id=c.user_type_id
WHERE t.name NOT IN ('sysdiagrams','__MigrationHistory') ORDER BY t.name, c.column_id
"@
$fks = Q @"
SELECT fk.name, pt.name, pc.name, rt.name, rc.name,
  (SELECT COUNT(*) FROM sys.foreign_key_columns x WHERE x.constraint_object_id=fk.object_id)
FROM sys.foreign_keys fk
JOIN sys.foreign_key_columns f ON f.constraint_object_id=fk.object_id
JOIN sys.tables pt ON pt.object_id=f.parent_object_id
JOIN sys.columns pc ON pc.object_id=f.parent_object_id AND pc.column_id=f.parent_column_id
JOIN sys.tables rt ON rt.object_id=f.referenced_object_id
JOIN sys.columns rc ON rc.object_id=f.referenced_object_id AND rc.column_id=f.referenced_column_id
ORDER BY pt.name, f.parent_column_id
"@

$limit = @($Only.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$tbl = [ordered]@{}
foreach ($c in $cols) {
    $t = $c[0]
    if ($limit.Count -and $limit -notcontains $t) { continue }
    if (-not $tbl.Contains($t)) {
        $tbl[$t] = [pscustomobject]@{ Table = $t; Class = (Clean (Singular $t)); Cols = New-Object System.Collections.ArrayList
                                         Navs = New-Object System.Collections.ArrayList; Colls = New-Object System.Collections.ArrayList }
    }
    [void]$tbl[$t].Cols.Add([pscustomobject]@{
        Name = $c[1]; Prop = (Clean $c[1]); Type = $c[2]; Len = [int]$c[3]; Prec = [int]$c[4]; Scale = [int]$c[5]
        Null = $c[6] -eq '1'; Ident = $c[7] -eq '1'; PK = $c[8] -eq '1'; PKOrd = [int]$c[9] })
}
$classNames = @{}
foreach ($t in $tbl.Values) {
    # avoid class-name collisions
    $n = $t.Class; $i = 1
    while ($classNames.ContainsKey($n)) { $n = $t.Class + $i; $i++ }
    $t.Class = $n; $classNames[$n] = $t
    $t | Add-Member Set (Plural $n)
    foreach ($c in $t.Cols) { if ($c.Prop -eq $t.Class) { $c.Prop = $c.Prop + '1' } }   # Country.Country -> Country1
}

function ClrType($c) {
    $v = switch ($c.Type) {
        'int' { 'int' } 'bigint' { 'long' } 'smallint' { 'short' } 'tinyint' { 'byte' } 'bit' { 'bool' }
        { $_ -in 'decimal', 'numeric', 'money', 'smallmoney' } { 'decimal' }
        'float' { 'double' } 'real' { 'float' }
        { $_ -in 'date', 'datetime', 'datetime2', 'smalldatetime' } { 'DateTime' }
        'datetimeoffset' { 'DateTimeOffset' } 'time' { 'TimeSpan' } 'uniqueidentifier' { 'Guid' }
        { $_ -in 'binary', 'varbinary', 'image', 'timestamp', 'rowversion' } { 'byte[]' }
        default { 'string' }
    }
    if ($c.Null -and $v -notin 'string', 'byte[]') { $v += '?' }
    $v
}

# ---------- navigation properties (single-column FKs)
$fluent = New-Object System.Collections.ArrayList
$skipped = @()
foreach ($f in $fks) {
    if ([int]$f[5] -gt 1) { $skipped += "$($f[1]).$($f[2]) ($($f[0]) composite)"; continue }
    if (-not $tbl.Contains($f[1]) -or -not $tbl.Contains($f[3])) { continue }
    $dep = $tbl[$f[1]]; $pri = $tbl[$f[3]]
    $fkCol = $dep.Cols | Where-Object Name -eq $f[2]
    $used = @($dep.Cols.Prop) + @($dep.Navs | ForEach-Object Name) + @($dep.Colls | ForEach-Object Name)
    $nav = $pri.Class; $i = 1
    while ($used -contains $nav -or $nav -eq $dep.Class) { $nav = $pri.Class + $i; $i++ }
    [void]$dep.Navs.Add([pscustomobject]@{ Name = $nav; Type = $pri.Class })
    $pused = @($pri.Cols.Prop) + @($pri.Navs | ForEach-Object Name) + @($pri.Colls | ForEach-Object Name)
    $coll = $dep.Set; $i = 1
    while ($pused -contains $coll -or $coll -eq $pri.Class) { $coll = $dep.Set + $i; $i++ }
    [void]$pri.Colls.Add([pscustomobject]@{ Name = $coll; Type = $dep.Class })
    $req = if ($fkCol.Null) { 'WithOptional' } else { 'WithRequired' }
    [void]$fluent.Add(@"
            modelBuilder.Entity<$($pri.Class)>()
                .HasMany(e => e.$coll)
                .$req(e => e.$nav)
                .HasForeignKey(e => e.$($fkCol.Prop))
                .WillCascadeOnDelete(false);
"@)
}

# ---------- write entity classes
$outDir = Join-Path $ProjectDir $Folder
New-Item -ItemType Directory -Force $outDir | Out-Null
$enc = New-Object Text.UTF8Encoding $true
$written = @()
foreach ($t in $tbl.Values) {
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine("namespace $Namespace")
    [void]$sb.AppendLine("{")
    [void]$sb.AppendLine("    using System;")
    [void]$sb.AppendLine("    using System.Collections.Generic;")
    [void]$sb.AppendLine("    using System.ComponentModel.DataAnnotations;")
    [void]$sb.AppendLine("    using System.ComponentModel.DataAnnotations.Schema;")
    [void]$sb.AppendLine("    using System.Data.Entity.Spatial;")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("    [Table(`"$($t.Table)`")]")   # always: EF6 would otherwise pluralize the table name
    [void]$sb.AppendLine("    public partial class $($t.Class)")
    [void]$sb.AppendLine("    {")
    if ($t.Colls.Count) {
        [void]$sb.AppendLine("        [System.Diagnostics.CodeAnalysis.SuppressMessage(`"Microsoft.Usage`", `"CA2214:DoNotCallOverridableMethodsInConstructors`")]")
        [void]$sb.AppendLine("        public $($t.Class)()")
        [void]$sb.AppendLine("        {")
        foreach ($cl in $t.Colls) { [void]$sb.AppendLine("            $($cl.Name) = new HashSet<$($cl.Type)>();") }
        [void]$sb.AppendLine("        }")
        [void]$sb.AppendLine("")
    }
    $pkCount = @($t.Cols | Where-Object PK).Count
    $first = $true
    foreach ($c in $t.Cols) {
        if (-not $first) { [void]$sb.AppendLine("") }; $first = $false
        $clr = ClrType $c
        if ($c.PK) {
            if ($pkCount -gt 1) { [void]$sb.AppendLine("        [Key]"); [void]$sb.AppendLine("        [Column(Order = $($c.PKOrd - 1))]") }
            else { [void]$sb.AppendLine("        [Key]") }
            if (-not $c.Ident -and $clr -match '^(int|long|short|byte)$') { [void]$sb.AppendLine("        [DatabaseGenerated(DatabaseGeneratedOption.None)]") }
        }
        if ($c.Prop -ne $c.Name -and $pkCount -le 1) { [void]$sb.AppendLine("        [Column(`"$($c.Name)`")]") }
        elseif ($c.Prop -ne $c.Name) { [void]$sb.AppendLine("        [Column(`"$($c.Name)`", Order = $($c.PKOrd - 1))]") }
        if ($clr -eq 'string' -and -not $c.Null) { [void]$sb.AppendLine("        [Required]") }
        if ($clr -eq 'string' -and $c.Len -gt 0) {
            $len = if ($c.Type -in 'nvarchar', 'nchar') { $c.Len / 2 } else { $c.Len }
            [void]$sb.AppendLine("        [StringLength($len)]")
        }
        if ($c.Type -in 'date') { [void]$sb.AppendLine("        [Column(TypeName = `"date`")]") }
        if ($c.Type -in 'money', 'smallmoney') { [void]$sb.AppendLine("        [Column(TypeName = `"$($c.Type)`")]") }
        if ($c.Type -in 'timestamp', 'rowversion') { [void]$sb.AppendLine("        [Timestamp]") }
        [void]$sb.AppendLine("        public $clr $($c.Prop) { get; set; }")
    }
    foreach ($n in $t.Navs) {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("        public virtual $($n.Type) $($n.Name) { get; set; }")
    }
    foreach ($cl in $t.Colls) {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("        [System.Diagnostics.CodeAnalysis.SuppressMessage(`"Microsoft.Usage`", `"CA2227:CollectionPropertiesShouldBeReadOnly`")]")
        [void]$sb.AppendLine("        public virtual ICollection<$($cl.Type)> $($cl.Name) { get; set; }")
    }
    [void]$sb.AppendLine("    }")
    [void]$sb.AppendLine("}")
    $file = Join-Path $outDir "$($t.Class).cs"
    [IO.File]::WriteAllText($file, $sb.ToString(), $enc)
    $written += "$Folder\$($t.Class).cs"
}

# ---------- context
$decimalCfg = foreach ($t in $tbl.Values) {
    foreach ($c in $t.Cols | Where-Object { $_.Type -in 'decimal', 'numeric' -and -not ($_.Prec -eq 18 -and $_.Scale -eq 2) }) {
@"
            modelBuilder.Entity<$($t.Class)>()
                .Property(e => e.$($c.Prop))
                .HasPrecision($($c.Prec), $($c.Scale));
"@
    }
}
$sets = ($tbl.Values | ForEach-Object { "        public virtual DbSet<$($_.Class)> $($_.Set) { get; set; }" }) -join "`r`n"
$body = (@($decimalCfg) + @($fluent) | Where-Object { $_ }) -join "`r`n`r`n"
$ctx = @"
using System;
using System.ComponentModel.DataAnnotations.Schema;
using System.Data.Entity;
using System.Linq;

namespace $Namespace
{
    public partial class $ContextName : DbContext
    {
        public $ContextName()
            : base("name=$ContextName")
        {
        }

$sets

        protected override void OnModelCreating(DbModelBuilder modelBuilder)
        {
$body
        }
    }
}
"@
[IO.File]::WriteAllText((Join-Path $outDir "$ContextName.cs"), $ctx, $enc)
$written = @("$Folder\$ContextName.cs") + $written

"Generated $($written.Count) files in $outDir"
$tbl.Values | ForEach-Object { "  $($_.Table) -> $($_.Class) (DbSet $($_.Set))" + $(if ($_.Navs.Count) { ' navs: ' + (($_.Navs | ForEach-Object Name) -join ',') } else { '' }) }
if ($skipped) { "Skipped composite FKs (configure by hand): $($skipped -join '; ')" }

if ($NoProjectUpdate) { return }

# ---------- csproj: add Compile entries
$csproj = Get-ChildItem $ProjectDir -Filter *.csproj | Select-Object -First 1
if ($csproj) {
    $xml = [IO.File]::ReadAllText($csproj.FullName)
    if ($xml -match '<Project Sdk=') { "SDK-style csproj - files are included automatically." }
    else {
        $new = $written | Where-Object { $xml -notmatch [regex]::Escape("Compile Include=`"$_`"") }
        if ($new) {
            $items = ($new | ForEach-Object { "    <Compile Include=`"$_`" />" }) -join "`r`n"
            $xml = $xml -replace '(\s*)</Project>\s*$', "`r`n  <ItemGroup>`r`n$items`r`n  </ItemGroup>`r`n</Project>"
            [IO.File]::WriteAllText($csproj.FullName, $xml, $enc)
            "Added $(@($new).Count) Compile entries to $($csproj.Name) (VS will ask to reload - click Reload All)."
        }
    }
}

# ---------- App.config: connection string
$appConfig = Join-Path $ProjectDir 'App.config'
if (Test-Path $appConfig) {
    $cfg = [IO.File]::ReadAllText($appConfig)
    if ($cfg -notmatch "name=`"$ContextName`"") {
        $cs = "    <add name=`"$ContextName`" connectionString=`"data source=$Server;initial catalog=$Database;integrated security=True;MultipleActiveResultSets=True;App=EntityFramework`" providerName=`"System.Data.SqlClient`" />"
        if ($cfg -match '<connectionStrings>') { $cfg = $cfg -replace '<connectionStrings>', "<connectionStrings>`r`n$cs" }
        else { $cfg = $cfg -replace '(\s*)</startup>', "`$1</startup>`r`n  <connectionStrings>`r`n$cs`r`n  </connectionStrings>" }
        [IO.File]::WriteAllText($appConfig, $cfg, $enc)
        "Added connection string '$ContextName' to App.config."
    }
}
