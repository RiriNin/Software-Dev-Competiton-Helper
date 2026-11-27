<#
.SYNOPSIS
  Shows which package versions are usable OFFLINE (binaries present in the local NuGet / Gradle caches).
  Use it before adding/upgrading any dependency.
.EXAMPLE
  Check-OfflineCache.ps1
  Check-OfflineCache.ps1 -Nuget newtonsoft.json -Maven androidx.navigation:navigation-compose
#>
param(
    [string[]]$Nuget = @('entityframework', 'newtonsoft.json', 'microsoft.entityframeworkcore.sqlserver',
                         'microsoft.entityframeworkcore.design', 'microsoft.entityframeworkcore.tools',
                         'swashbuckle.aspnetcore', 'microsoft.aspnetcore.openapi'),
    [string[]]$Maven = @('androidx.navigation:navigation-compose', 'androidx.compose.material:material-icons-extended',
                         'androidx.compose.material3:material3', 'androidx.activity:activity-compose',
                         'androidx.core:core-ktx', 'androidx.lifecycle:lifecycle-runtime-ktx', 'androidx.compose.ui:ui')
)
$nugetRoot = Join-Path $env:USERPROFILE '.nuget\packages'
$gradleRoot = Join-Path $env:USERPROFILE '.gradle\caches\modules-2\files-2.1'

"## NuGet (global packages folder)"
foreach ($n in $Nuget) {
    $d = Join-Path $nugetRoot $n.ToLower()
    $v = if (Test-Path $d) { (Get-ChildItem $d -Directory | Where-Object { Get-ChildItem $_.FullName -Filter *.nupkg -ErrorAction SilentlyContinue } |
            Sort-Object { try { [version]($_.Name -replace '-.*$', '') } catch { [version]'0.0' } } | ForEach-Object Name) -join ', ' } else { '' }
    "- $n : $(if ($v) { $v } else { 'NOT CACHED' })"
}

""
"## Gradle (modules-2; versions with .aar/.jar binaries; KMP libs checked as <name>-android too)"
foreach ($m in $Maven) {
    $g, $a = $m.Split(':')
    $found = @()
    foreach ($name in @($a, "$a-android")) {
        $d = Join-Path $gradleRoot "$g\$name"
        if (-not (Test-Path $d)) { continue }
        foreach ($ver in Get-ChildItem $d -Directory) {
            if (Get-ChildItem $ver.FullName -Recurse -Include *.aar, *.jar -ErrorAction SilentlyContinue | Select-Object -First 1) {
                $found += "$($ver.Name)$(if ($name -ne $a) { '(android)' })"
            }
        }
    }
    "- $m : $(if ($found) { ($found | Select-Object -Unique) -join ', ' } else { 'NOT CACHED' })"
}
""
"Note: Compose libs come from the BOM in app/build.gradle.kts; if a build says 'No cached version', pin that"
"library to a listed version or raise compileSdk (core-ktx 1.19 needs compileSdk 37)."
