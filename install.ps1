<#
.SYNOPSIS
  Installs the worldskills-helper skill into Claude Code (~/.claude/skills) by copying it.
  Re-run after `git pull` to update.
#>
$src = Join-Path $PSScriptRoot 'skills\worldskills-helper'
$dst = Join-Path $env:USERPROFILE '.claude\skills\worldskills-helper'
if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
Copy-Item $src $dst -Recurse
"Installed to $dst"
"In Claude Code say: 'use worldskills-helper to analyze <resources folder>'"
