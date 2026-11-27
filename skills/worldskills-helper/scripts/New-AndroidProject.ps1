<#
.SYNOPSIS
  Creates an Android Jetpack Compose + Navigation Compose (NavHost) project in the user's style from
  the bundled template (same Gradle/AGP/Compose versions as the user's working projects -> builds
  offline from the local Gradle cache). Optionally copies TP images into res/drawable with valid names.
.EXAMPLE
  New-AndroidProject.ps1 -Name MobileFood -Dir C:\Comp -Images "C:\Comp\Resources\images"
#>
param(
    [Parameter(Mandatory)] [string]$Name,       # e.g. MobileFood  -> package com.example.mobilefood
    [Parameter(Mandatory)] [string]$Dir,
    [string]$Images,
    [switch]$NoBuild,
    [switch]$NoOpen
)
$ErrorActionPreference = 'Stop'
$S = $PSScriptRoot
$tpl = Join-Path (Split-Path $S) 'templates\android-compose'
$root = Join-Path $Dir $Name
if (Test-Path $root) { throw "$root already exists." }
$pkg = ($Name.ToLower() -replace '[^a-z0-9]', '')
$enc = New-Object Text.UTF8Encoding $false

Get-ChildItem $tpl -Recurse -File -Force | ForEach-Object {
    $rel = $_.FullName.Substring($tpl.Length + 1).Replace('__pkg__', $pkg)
    $dest = Join-Path $root $rel
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    if ($_.Extension -in '.jar', '.webp', '.png') { Copy-Item $_.FullName $dest; return }
    $t = [IO.File]::ReadAllText($_.FullName).Replace('__pkg__', $pkg).Replace('__NAME__', $Name)
    [IO.File]::WriteAllText($dest, $t, $enc)
}

# local.properties -> SDK location
$sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
if (Test-Path $sdk) { [IO.File]::WriteAllText((Join-Path $root 'local.properties'), "sdk.dir=$($sdk.Replace('\','\\').Replace(':','\:'))`n", $enc) }
"Created $root  (package com.example.$pkg)"

if ($Images) {
    $dr = Join-Path $root 'app\src\main\res\drawable'
    Get-ChildItem $Images -File | Where-Object { $_.Extension -match '^\.(png|jpe?g|webp|gif)$' } | ForEach-Object {
        $n = ($_.BaseName.ToLower() -replace '[^a-z0-9_]', '_')
        if ($n -match '^\d') { $n = 'img_' + $n }
        Copy-Item $_.FullName (Join-Path $dr ($n + $_.Extension.ToLower()))
        if ($n -ne $_.BaseName) { "  image $($_.Name) -> R.drawable.$n" }
    }
}

if (-not $NoBuild) { & (Join-Path $S 'Build-Project.ps1') -Path $root }
if (-not $NoOpen) { & (Join-Path $S 'Open-InIde.ps1') -Path $root -Ide studio }
