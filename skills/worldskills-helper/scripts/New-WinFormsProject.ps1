<#
.SYNOPSIS
  Creates a WinForms (.NET Framework 4.8.1) + EF6 6.5.1 solution in the user's style, fully offline
  (EF6 is unpacked from the local NuGet cache), optionally generates the EF6 model, builds once and
  opens it in Visual Studio.
.EXAMPLE
  New-WinFormsProject.ps1 -Name PhVendors -Dir C:\Comp -Database PHVendorDb
#>
param(
    [Parameter(Mandatory)] [string]$Name,
    [Parameter(Mandatory)] [string]$Dir,
    [string]$Database,
    [string]$Server = '.\SQLEXPRESS',
    [switch]$NoOpen
)
$ErrorActionPreference = 'Stop'
$S = $PSScriptRoot
$tpl = Join-Path (Split-Path $S) 'templates\winforms-ef6'
$root = Join-Path $Dir $Name
if (Test-Path $root) { throw "$root already exists." }
$guid = [guid]::NewGuid().ToString().ToUpper()
$enc = New-Object Text.UTF8Encoding $true

Get-ChildItem $tpl -Recurse -File | ForEach-Object {
    $rel = $_.FullName.Substring($tpl.Length + 1).Replace('__NAME__', $Name)
    $dest = Join-Path $root $rel
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    $text = [IO.File]::ReadAllText($_.FullName).Replace('__NAME__', $Name).Replace('__GUID__', $guid)
    if ($_.Name -like '*.slnx') { $text = $text.Replace("Id=`"$guid`"", "Id=`"$($guid.ToLower())`"") }
    [IO.File]::WriteAllText($dest, $text, $enc)
}

# EF6 offline: unpack the cached nupkg into packages\EntityFramework.6.5.1 (same as NuGet restore)
$nupkg = Join-Path $env:USERPROFILE '.nuget\packages\entityframework\6.5.1\entityframework.6.5.1.nupkg'
if (-not (Test-Path $nupkg)) { throw "EntityFramework 6.5.1 is not in the NuGet cache ($nupkg)." }
$pkgDir = Join-Path $root 'packages\EntityFramework.6.5.1'
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory($nupkg, $pkgDir)
Copy-Item $nupkg (Join-Path $pkgDir 'EntityFramework.6.5.1.nupkg')
"Created $root (EF6 6.5.1 unpacked from local cache)"

$proj = Join-Path $root $Name
if ($Database) {
    & (Join-Path $S 'New-Ef6Model.ps1') -Database $Database -ProjectDir $proj -Namespace "$Name.Models" -Server $Server
} else {
    # keep it compiling without a model: placeholder context
    $ph = "using System.Data.Entity;`r`n`r`nnamespace $Name.Models`r`n{`r`n    public partial class Model1 : DbContext`r`n    {`r`n        public Model1() : base(`"name=Model1`") { }`r`n    }`r`n}`r`n"
    New-Item -ItemType Directory -Force (Join-Path $proj 'Models') | Out-Null
    [IO.File]::WriteAllText((Join-Path $proj 'Models\Model1.cs'), $ph, $enc)
    $cs = Join-Path $proj "$Name.csproj"
    $x = [IO.File]::ReadAllText($cs).Replace('<Compile Include="Nin.cs" />', "<Compile Include=`"Models\Model1.cs`" />`r`n    <Compile Include=`"Nin.cs`" />")
    [IO.File]::WriteAllText($cs, $x, $enc)
    "No -Database given: placeholder Models\Model1.cs created (run New-Ef6Model.ps1 later)."
}

& (Join-Path $S 'Build-Project.ps1') -Path (Join-Path $root "$Name.slnx")
if (-not $NoOpen) { & (Join-Path $S 'Open-InIde.ps1') -Path (Join-Path $root "$Name.slnx") }
