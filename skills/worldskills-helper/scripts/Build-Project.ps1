<#
.SYNOPSIS
  Builds a .sln/.slnx/.csproj (MSBuild or dotnet) or an Android project (gradlew --offline) and
  prints only a compact result: errors (deduplicated) + warning count.
.EXAMPLE
  Build-Project.ps1 -Path C:\Comp\PhVendors\PhVendors.slnx
  Build-Project.ps1 -Path C:\Comp\MobileApp            # Android (folder with gradlew.bat)
#>
param(
    [Parameter(Mandatory)] [string]$Path,
    [string]$Task = 'assembleDebug',
    [int]$MaxErrors = 25
)
$ErrorActionPreference = 'Continue'
if (-not (Test-Path $Path)) { "BUILD FAILED - path not found: $Path"; exit 1 }
$p = (Resolve-Path $Path).Path

function Show($lines, $errPattern) {
    $errs = $lines | Where-Object { $_ -match $errPattern } | ForEach-Object { $_.Trim() } | Select-Object -Unique
    $warn = @($lines | Where-Object { $_ -match '(: warning |^w: )' } | Select-Object -Unique).Count
    if ($errs) {
        "BUILD FAILED - $(@($errs).Count) error(s), $warn warning(s):"
        $errs | Select-Object -First $MaxErrors | ForEach-Object { '  ' + ($_ -replace '\s*\[[^\]]+\.(cs|vb)proj\]$', '') }
        exit 1
    }
    "BUILD OK ($warn warnings)"
}

# Android
$gradlew = if (Test-Path (Join-Path $p 'gradlew.bat')) { Join-Path $p 'gradlew.bat' } else { $null }
if ($gradlew) {
    if (-not $env:JAVA_HOME) {
        $jbr = 'C:\Program Files\Android\Android Studio\jbr'
        if (Test-Path $jbr) { $env:JAVA_HOME = $jbr }
    }
    Push-Location $p
    $out = & $gradlew $Task --offline --console=plain -q 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    Pop-Location
    if ($code -ne 0 -and -not ($out -match '^e: ')) {
        "BUILD FAILED (exit $code):"
        $out | Where-Object { $_ -match 'error|wrong|failed|Could not|requires|^\s+\d+\.\s|^> ' -and $_ -notmatch 'Run with|Get more help|BUILD FAILED in' } |
            Select-Object -First $MaxErrors | ForEach-Object { '  ' + $_.Trim() }
        "  (offline: a 'No cached version' error means pick a version listed by Check-OfflineCache.ps1)"
        exit 1
    }
    Show $out '^e: |error:'
    $apk = Get-ChildItem (Join-Path $p 'app\build\outputs\apk') -Recurse -Filter *.apk -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Desc | Select-Object -First 1
    if ($apk) { "APK: $($apk.FullName)" }
    return
}

# .NET
$item = Get-Item $p
if ($item.PSIsContainer) {
    $item = Get-ChildItem $p -Include *.slnx, *.sln, *.csproj -Recurse -Depth 2 | Select-Object -First 1
    if (-not $item) { throw "No .sln/.slnx/.csproj/gradlew.bat in $p" }
}
$file = $item.FullName
$sdkStyle = $false
if ($file -like '*.csproj') { $sdkStyle = ([IO.File]::ReadAllText($file) -match '<Project Sdk=') }
else {
    # solution: SDK-style if every csproj it contains is SDK-style
    $projs = Get-ChildItem (Split-Path $file) -Filter *.csproj -Recurse -Depth 2
    $sdkStyle = $projs -and -not ($projs | Where-Object { [IO.File]::ReadAllText($_.FullName) -notmatch '<Project Sdk=' })
}

if ($sdkStyle) {
    $out = & dotnet build $file -nologo -clp:NoSummary -v:q 2>&1 | ForEach-Object { "$_" }
} else {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $msbuild = & $vswhere -latest -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' | Select-Object -First 1
    if (-not $msbuild) { throw 'MSBuild.exe not found (Visual Studio).' }
    $out = & $msbuild $file -nologo -v:q -clp:NoSummary -m 2>&1 | ForEach-Object { "$_" }
}
Show $out ': error |error MSB|error CS'
$exe = Get-ChildItem (Split-Path $file) -Recurse -Filter *.exe -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\bin\\Debug\\' -and $_.FullName -notmatch '\\(obj|packages)\\' } |
    Sort-Object LastWriteTime -Desc | Select-Object -First 1
if ($exe) { "EXE: $($exe.FullName)" }
