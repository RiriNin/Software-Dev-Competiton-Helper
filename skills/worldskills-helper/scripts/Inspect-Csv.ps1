<#
.SYNOPSIS
  Finds sabotage / dirty data in competition CSV files and explains each trap with the C# fix.
  Parses with Microsoft.VisualBasic.FileIO.TextFieldParser - the same parser the WinForms app uses -
  so what it reports is what the app will see. Read-only: never modifies the CSVs.

  Checks: encoding/BOM, mojibake, mixed line endings, blank lines, wrong column counts, invisible
  characters (zero-width, NBSP, BOM inside text, control chars) with exact code points, leading/trailing
  spaces, empty required values, per-column type outliers (numbers/dates that do not parse), currency
  symbols / thousand separators, mixed date formats, negative or zero amounts, case/spelling variants
  in category columns, duplicate IDs, duplicate rows, invalid emails/phones, references to IDs missing
  in another CSV (e.g. Products.VendorID -> vendors.csv).
.EXAMPLE
  Inspect-Csv.ps1 -Path C:\...\Resources\PH
  Inspect-Csv.ps1 -Path C:\...\products_data.csv -Examples 5
#>
param(
    [Parameter(Mandatory)] [string]$Path,
    [int]$Examples = 3
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName Microsoft.VisualBasic
$files = if ((Get-Item $Path).PSIsContainer) { Get-ChildItem $Path -Recurse -Filter *.csv } else { Get-Item $Path }

$invisible = @{
    0x200B = 'ZERO WIDTH SPACE'; 0x200C = 'ZERO WIDTH NON-JOINER'; 0x200D = 'ZERO WIDTH JOINER'
    0x200E = 'LEFT-TO-RIGHT MARK'; 0x200F = 'RIGHT-TO-LEFT MARK'; 0xFEFF = 'BOM / ZERO WIDTH NO-BREAK SPACE'
    0x00A0 = 'NO-BREAK SPACE'; 0x2060 = 'WORD JOINER'; 0x00AD = 'SOFT HYPHEN'; 0x202F = 'NARROW NO-BREAK SPACE'
    0x2007 = 'FIGURE SPACE'; 0x3000 = 'IDEOGRAPHIC SPACE'; 0x2028 = 'LINE SEPARATOR'; 0x202A = 'LTR EMBEDDING'
    0x202C = 'POP DIRECTIONAL'; 0x202D = 'LTR OVERRIDE'; 0x202E = 'RTL OVERRIDE'
}
$dateFormats = 'yyyy-MM-dd', 'yyyy/MM/dd', 'dd/MM/yyyy', 'MM/dd/yyyy', 'd/M/yyyy', 'M/d/yyyy', 'dd-MM-yyyy', 'MM-dd-yyyy',
               'dd-MMM-yyyy', 'dd MMM yyyy', 'MMM dd, yyyy', 'MMMM d, yyyy', 'yyyyMMdd', 'yyyy-MM-ddTHH:mm:ss', 'yyyy-MM-dd HH:mm:ss'
$inv = [Globalization.CultureInfo]::InvariantCulture

function Show($s) {
    # make hidden characters visible: <U+200B>
    $sb = New-Object Text.StringBuilder
    foreach ($ch in $s.ToCharArray()) {
        $c = [int]$ch
        if ($invisible.ContainsKey($c) -or $c -lt 32) { [void]$sb.Append(('<U+{0:X4}>' -f $c)) } else { [void]$sb.Append($ch) }
    }
    $sb.ToString()
}
function Strip($s) {
    $o = New-Object Text.StringBuilder
    foreach ($ch in $s.ToCharArray()) { $c = [int]$ch; if (-not ($invisible.ContainsKey($c) -or ($c -lt 32))) { [void]$o.Append($ch) } }
    $o.ToString().Trim()
}
function Date-Format($v) {
    foreach ($f in $dateFormats) { $d = [datetime]::MinValue; if ([datetime]::TryParseExact($v, $f, $inv, 'None', [ref]$d)) { return $f } }
    $null
}

$tables = @{}   # file -> @{ Headers; Rows }
$traps = New-Object System.Collections.ArrayList
function Add-Trap($file, $col, $kind, $count, $ex, $fix) {
    [void]$traps.Add([pscustomobject]@{ File = $file; Col = $col; Kind = $kind; Count = $count; Ex = (@($ex) | Select-Object -First $Examples); Fix = $fix })
}

foreach ($f in $files) {
    $name = $f.Name
    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    $raw = [IO.File]::ReadAllText($f.FullName)

    # ---- file-level
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        Add-Trap $name '(file)' 'UTF-8 BOM at file start' 1 @('first header gets an invisible <U+FEFF> prefix') 'SSMS Import Flat File handles it; if a column name shows a strange first character, rename it in Modify Columns.'
    }
    $crlf = ([regex]::Matches($raw, "`r`n")).Count; $lf = ([regex]::Matches($raw, "(?<!`r)`n")).Count
    if ($crlf -and $lf) { Add-Trap $name '(file)' 'Mixed line endings (CRLF + LF)' ($crlf + $lf) @("$crlf CRLF, $lf LF") 'Usually harmless; in the Import Data wizard set Row delimiter to {LF} if all rows arrive as one.' }
    if ($raw -match '[\u00C3\u00C2][\u0080-\u00BF]') { Add-Trap $name '(file)' 'Mojibake (UTF-8 read as ANSI, e.g. A-tilde + symbol instead of an n-tilde)' 1 @(([regex]::Match($raw, '.{0,10}[\u00C3\u00C2][\u0080-\u00BF].{0,10}').Value)) 'Import Data wizard: set the source Code page to 65001 (UTF-8).' }
    if ($raw -match ';' -and $raw -notmatch ',') { Add-Trap $name '(file)' 'Semicolon delimiter' 1 @('no commas found') 'Import Data wizard: Column delimiter = Semicolon.' }

    $p = New-Object Microsoft.VisualBasic.FileIO.TextFieldParser($f.FullName, [Text.Encoding]::UTF8)
    $p.SetDelimiters(','); $p.HasFieldsEnclosedInQuotes = $true; $p.TrimWhiteSpace = $false
    $headers = $null; $rows = New-Object System.Collections.ArrayList
    $blank = 0; $badCols = @(); $lineNo = 0; $malformed = @()
    while (-not $p.EndOfData) {
        try { $fields = $p.ReadFields() } catch { $malformed += "line $($p.ErrorLineNumber): $(Show $p.ErrorLine)"; continue }
        $lineNo = $p.LineNumber
        if ($null -eq $fields -or ($fields | Where-Object { (Strip $_) -ne '' }).Count -eq 0) { $blank++; continue }
        if (-not $headers) { $headers = $fields; continue }
        if ($fields.Count -ne $headers.Count) { $badCols += "row $($rows.Count + 1): $($fields.Count) fields -> $((Show ($fields -join ',')))" }
        [void]$rows.Add($fields)
    }
    $p.Close()
    if (-not $headers) { continue }
    $hdrClean = $headers | ForEach-Object { Strip $_ }
    $tables[$name] = @{ Headers = $hdrClean; Rows = $rows }

    $hdrBad = @(for ($i = 0; $i -lt $headers.Count; $i++) { if ($headers[$i] -ne $hdrClean[$i]) { Show $headers[$i] } })
    if ($hdrBad) { Add-Trap $name '(header)' 'Dirty header names' $hdrBad.Count $hdrBad 'Rename the column in the Modify Columns step.' }
    if ($blank) { Add-Trap $name '(file)' 'Blank / empty rows' $blank @("$blank rows with no values") 'SQL: WHERE <key column> IS NOT NULL in the INSERT ... SELECT.' }
    if ($badCols) { Add-Trap $name '(file)' "Rows with wrong column count (expected $($headers.Count))" $badCols.Count $badCols 'Import Flat File errors on it: fix that line in Notepad (often an unquoted comma), then re-import.' }
    if ($malformed) { Add-Trap $name '(file)' 'Malformed quotes (parser error)' $malformed.Count $malformed 'Fix the quote in Notepad before importing.' }

    # ---- whole-row duplicates
    $dupRows = @($rows | ForEach-Object { ($_ | ForEach-Object { Strip $_ }) -join [string][char]1 } | Group-Object | Where-Object Count -gt 1)
    if ($dupRows) { Add-Trap $name '(row)' 'Exact duplicate rows' (($dupRows | Measure-Object Count -Sum).Sum - $dupRows.Count) ($dupRows | ForEach-Object { ($_.Name -replace [string][char]1, ',') }) 'SQL: SELECT DISTINCT ... (only if the TP says duplicates are errors).' }

    # ---- per column
    for ($ci = 0; $ci -lt $headers.Count; $ci++) {
        $col = $hdrClean[$ci]
        $vals = @($rows | ForEach-Object { if ($ci -lt $_.Count) { $_[$ci] } else { $null } })
        $present = @($vals | Where-Object { $null -ne $_ })

        $hid = @($present | Where-Object { $s = $_; ($s.ToCharArray() | Where-Object { $invisible.ContainsKey([int]$_) -or [int]$_ -lt 32 }).Count -gt 0 })
        if ($hid) {
            $kinds = $hid | ForEach-Object { $_.ToCharArray() } | Where-Object { $invisible.ContainsKey([int]$_) -or [int]$_ -lt 32 } | ForEach-Object { '{0:X4} {1}' -f [int]$_, $(if ($invisible.ContainsKey([int]$_)) { $invisible[[int]$_] } else { 'CONTROL CHAR' }) } | Select-Object -Unique
            Add-Trap $name $col "Invisible characters: $($kinds -join '; ')" $hid.Count ($hid | ForEach-Object { Show $_ }) 'SQL: REPLACE(col, NCHAR(8203), '''') removes 200B, REPLACE(col, NCHAR(160), '' '') fixes 00A0, NCHAR(65279) = FEFF; then TRIM() before TRY_CAST.'
        }
        $sp = @($present | Where-Object { $_ -ne $_.Trim() -and $_.Trim() -ne '' })
        if ($sp) { Add-Trap $name $col 'Leading/trailing spaces' $sp.Count ($sp | ForEach-Object { "'$_'" }) 'SQL: TRIM(col) in the INSERT ... SELECT. Matters for logins: ''admin '' <> ''admin''.' }

        $clean = @($present | ForEach-Object { Strip $_ })
        $empty = @($clean | Where-Object { $_ -eq '' -or $_ -match '^(null|NULL|N/A|n/a|-|NaN)$' })
        if ($empty.Count) { Add-Trap $name $col 'Empty / null-like values' $empty.Count ($empty | ForEach-Object { "'$_'" } | Select-Object -Unique) 'Required: WHERE NULLIF(TRIM(col), '''') IS NOT NULL. Optional: NULLIF(TRIM(col), ''N/A'').' }
        $nonEmpty = @($clean | Where-Object { $_ -ne '' -and $_ -notmatch '^(null|NULL|N/A|n/a|-|NaN)$' })
        if (-not $nonEmpty) { continue }

        if ($col -match 'mail') {
            $bad = @($nonEmpty | Where-Object { $_ -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$' })
            if ($bad) { Add-Trap $name $col 'Invalid emails' $bad.Count $bad 'SQL: find them with col NOT LIKE ''%_@_%._%''; ask whether to skip or keep.' }
        }
        if ($col -match 'phone|mobile|contact.*no') {
            $bad = @($nonEmpty | Where-Object { ($_ -replace '[\s\-]', '') -notmatch '^(02\d{8}|09\d{9})$' })
            if ($bad) { Add-Trap $name $col 'Phones not matching 02XXXXXXXX / 09XXXXXXXXX' $bad.Count $bad 'SQL: REPLACE(REPLACE(col, ''-'', ''''), '' '', ''''); find bad ones with LEN(col) / col NOT LIKE ''0[29]%''.' }
        }
        if ($col -match 'phone|mobile') { continue }
        # type inference by majority
        $ints = @($nonEmpty | Where-Object { $_ -match '^-?\d+$' })
        $decs = @($nonEmpty | Where-Object { $d = 0.0; [decimal]::TryParse($_, [Globalization.NumberStyles]::Number, $inv, [ref]$d) })
        $dfmt = @($nonEmpty | ForEach-Object { Date-Format $_ } | Where-Object { $_ })
        $money = @($nonEmpty | Where-Object { $_ -match '^\s*(PHP|Php|P|\u20B1|\$)?\s*-?[\d,]+(\.\d+)?\s*(PHP|Php)?$' -and $_ -match '[^\d\.\-]' })
        $n = $nonEmpty.Count
        if ($dfmt.Count -ge $n * 0.6) {
            $byFmt = @($dfmt | Group-Object | Sort-Object Count -Descending)
            if ($byFmt.Count -gt 1) { Add-Trap $name $col "Mixed date formats" ($n - $byFmt[0].Count) ($byFmt | ForEach-Object { "$($_.Name) x$($_.Count)" }) 'SQL: COALESCE(TRY_CONVERT(date, col, 23), TRY_CONVERT(date, col, 103), TRY_CONVERT(date, col, 101))  (23 = yyyy-mm-dd, 103 = dd/mm/yyyy, 101 = mm/dd/yyyy)' }
            $bad = @($nonEmpty | Where-Object { -not (Date-Format $_) })
            if ($bad) { Add-Trap $name $col 'Values that are not valid dates' $bad.Count $bad 'SQL: TRY_CONVERT gives NULL -> WHERE ... IS NOT NULL skips them (e.g. 2025-02-30).' }
            $future = @($nonEmpty | Where-Object { $fm = Date-Format $_; $fm -and [datetime]::ParseExact($_, $fm, $inv) -gt (Get-Date) })
            if ($future) { Add-Trap $name $col 'Dates in the future' $future.Count $future 'Check the TP: future order dates may be invalid data.' }
        } elseif (($decs.Count + $money.Count) -ge $n * 0.6) {
            if ($money) { Add-Trap $name $col 'Currency symbols / thousand separators' $money.Count $money 'SQL: TRY_CAST(REPLACE(REPLACE(col, ''P'', ''''), '','', '''') AS decimal(10,2))' }
            $bad = @($nonEmpty | Where-Object { $d = 0.0; -not [decimal]::TryParse(($_ -replace '[^\d\.\-]', ''), [Globalization.NumberStyles]::Number, $inv, [ref]$d) })
            if ($bad) { Add-Trap $name $col 'Values that are not numbers' $bad.Count $bad 'SQL: WHERE TRY_CAST(col AS decimal(10,2)) IS NOT NULL.' }
            $neg = @($nonEmpty | Where-Object { $d = 0.0; [decimal]::TryParse(($_ -replace '[^\d\.\-]', ''), [Globalization.NumberStyles]::Number, $inv, [ref]$d) -and $d -le 0 })
            if ($neg -and $col -notmatch 'ID$') { Add-Trap $name $col 'Zero or negative numbers' $neg.Count $neg 'SQL: WHERE TRY_CAST(col AS decimal(10,2)) > 0 (ask if 0 is allowed).' }

        } else {
            # text column: categories / emails / phones
            $distinct = @($nonEmpty | Select-Object -Unique)
            if ($distinct.Count -le 15 -and $n -ge 10 -and $distinct.Count -le $n * 0.5) {
                $groups = $nonEmpty | Group-Object { ($_ -replace '[^A-Za-z0-9]', '').ToLower() } | Where-Object { @($_.Group | Select-Object -Unique).Count -gt 1 }
                foreach ($g in $groups) { Add-Trap $name $col 'Category spelling/case variants' ($g.Count) (@($g.Group | Group-Object -CaseSensitive | ForEach-Object { "'$($_.Name)' x$($_.Count)" })) 'SQL: CASE LOWER(TRIM(col)) WHEN ''completed'' THEN ''Completed'' ... END - must match the CHECK constraint exactly.' }
                $vals2 = ($nonEmpty | Group-Object | Sort-Object Count -Descending | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join ', '
                Add-Trap $name $col 'Category values (check against TP / SQL CHECK)' $distinct.Count @($vals2) 'Compare with the TP / CHECK constraint; anything else is a trap.'
            }
            if ($col -notmatch 'desc|note|comment|address') {
                $dupT = @($nonEmpty | Group-Object { $_.ToLower() } | Where-Object Count -gt 1)
                if ($dupT -and $col -match 'name|user|email|code') { Add-Trap $name $col 'Duplicate values (unique column?)' $dupT.Count ($dupT | ForEach-Object { "'$($_.Group[0])' x$($_.Count)" }) 'Only a problem if the column is UNIQUE: keep one with ROW_NUMBER().' }
            }
        }
    }
}

# ---- cross-file references: column XxxID in one file -> first column XxxID of another file
function Is-Unique($tbl) { $v = @($tables[$tbl].Rows | ForEach-Object { Strip $_[0] }); @($v | Select-Object -Unique).Count -eq $v.Count }
foreach ($a in $tables.Keys) {
    $ha = $tables[$a].Headers
    # own key column: first column, not a key of another file
    $ownKey = -not ($tables.Keys | Where-Object { $_ -ne $a -and $tables[$_].Headers[0] -eq $ha[0] -and (Is-Unique $_) })
    if ($ownKey -and $ha[0] -match 'ID$') {
        $dup = @($tables[$a].Rows | ForEach-Object { Strip $_[0] } | Group-Object | Where-Object Count -gt 1)
        if ($dup) { Add-Trap $a $ha[0] 'Duplicate IDs' $dup.Count ($dup | ForEach-Object { "$($_.Name) x$($_.Count)" }) 'SQL: keep one per id: ROW_NUMBER() OVER (PARTITION BY id ORDER BY id) = 1.' }
    }
    if (-not ($ha | Where-Object { $_ -match 'ID$' } | Select-Object -First 1) -or ($ownKey -eq $false -and $ha[0] -match 'ID$')) {
        if (-not $ownKey) { Add-Trap $a '(file)' "No own ID column ($($ha[0]) is a reference)" 1 @('rows get a new IDENTITY id in the DB') 'Insert without an id (IDENTITY creates it). Duplicate rows may be real repeat orders - check the TP.' }
    }
    for ($ci = 0; $ci -lt $ha.Count; $ci++) {
        if ($ha[$ci] -notmatch 'ID$') { continue }
        if ($ci -eq 0 -and $ownKey) { continue }
        $target = $tables.Keys | Where-Object { $_ -ne $a -and $tables[$_].Headers[0] -eq $ha[$ci] -and (Is-Unique $_) } | Select-Object -First 1
        if (-not $target) { continue }
        $ids = @{}; foreach ($r in $tables[$target].Rows) { $ids[(Strip $r[0])] = 1 }
        $missing = @($tables[$a].Rows | ForEach-Object { if ($ci -lt $_.Count) { Strip $_[$ci] } } | Where-Object { $_ -and -not $ids.ContainsKey($_) })
        if ($missing) { Add-Trap $a $ha[$ci] "References missing in $target" $missing.Count ($missing | Group-Object | ForEach-Object { "$($_.Name) x$($_.Count)" }) "Import $target first. SQL: WHERE EXISTS (SELECT 1 FROM <target> t WHERE t.<id> = s.$($ha[$ci])) - the FK would fail otherwise." }
        else { [void]$traps.Add([pscustomobject]@{ File = $a; Col = $ha[$ci]; Kind = "OK: all values exist in $target"; Count = 0; Ex = @(); Fix = '' }) }
    }
}

# ---- report
"# CSV trap report: $Path"
foreach ($t in $tables.Keys | Sort-Object) { "- $t : $($tables[$t].Rows.Count) data rows, columns: $($tables[$t].Headers -join ', ')" }
""
$real = @($traps | Where-Object { $_.Kind -notmatch '^OK:|^Category values' })
if (-not $real) { "No traps found." }
foreach ($g in $traps | Group-Object File) {
    "## $($g.Name)"
    foreach ($t in $g.Group) {
        if ($t.Kind -match '^OK:') { "- [$($t.Col)] $($t.Kind)"; continue }
        "- [$($t.Col)] **$($t.Kind)**$(if ($t.Count) { " - $($t.Count)" })"
        foreach ($e in $t.Ex) { "    e.g. $e" }
        if ($t.Fix) { "    fix: $($t.Fix)" }
    }
}
""
"## SSMS import + SQL cleaning (manual, competition way)"
@'
1. SSMS: right-click DB -> Tasks -> Import Flat File -> pick CSV -> table name stg_<file>
   -> Modify Columns: set EVERY column to nvarchar(MAX) + Allow Nulls (dirty rows still load) -> Finish.
   (Practice shortcut: Import-Staging.ps1 does exactly this.)
2. Clean + copy into the real table, keeping the CSV ids so the foreign keys still match:
   SET IDENTITY_INSERT Products ON;
   INSERT INTO Products (ProductID, VendorID, ProductName, Price, Description)
   SELECT TRIM(ProductID), TRIM(VendorID), TRIM(ProductName),
          TRY_CAST(TRIM(REPLACE(Price, NCHAR(8203), '')) AS decimal(10,2)), NULLIF(TRIM(Description), '')
   FROM stg_products_data
   WHERE TRY_CAST(TRIM(REPLACE(Price, NCHAR(8203), '')) AS decimal(10,2)) > 0;
   SET IDENTITY_INSERT Products OFF;
3. Check counts (SELECT COUNT(*) ...), then DROP TABLE stg_products_data;
Spot hidden characters yourself:
   SELECT Price, LEN(Price), UNICODE(SUBSTRING(Price, 3, 1)) FROM stg_products_data   -- 8203 = zero-width space
'@
