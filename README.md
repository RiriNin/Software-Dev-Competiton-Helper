# Software Dev Competition Helper

A Claude Code skill (`worldskills-helper`) for **practicing** WorldSkills Software Application
Development / IT Software Solutions for Business. AI is not allowed at the real competition, so the
skill builds the test project visibly and writes down how to do every step by hand.

## What it does

1. **Analyze** a test-project resources folder: PDFs, SQL, CSV (flags hidden zero-width characters),
   images, provided APIs, then writes `ANALYSIS.md` with a requirement checklist and a build plan.
2. **Scaffold** in your own style, fully offline:
   - WinForms .NET Framework 4.8.1 + EF6 6.5.1 (`Nin.db`, `Model1`, BindingSources)
   - EF6 "Code First from database" model generated from the live DB (same naming as the VS wizard)
   - Android Jetpack Compose + Navigation Compose (NavHost) + material-icons-extended
   - ASP.NET Core Web API + EF Core scaffold (guide)
3. **Build step by step, visibly** - in watch mode you see Visual Studio switch tabs, the code being typed and the\n   controls appearing in the designer - and log each step in `TRICKS.md` with the manual clicks and shortcuts.
4. **Verify** by building (errors only) and testing the running app in pure code (no mouse/screen use).

## Install

```powershell
git clone https://github.com/RiriNin/Software-Dev-Competiton-Helper
cd Software-Dev-Competiton-Helper
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Then in Claude Code: *"use worldskills-helper to analyze C:\...\Resources\PH and build it"*.

One-time IDE setting: Visual Studio -> Tools -> Options -> Environment -> Documents ->
tick **Reload modified files unless there are unsaved changes**.

## Scripts (`skills/worldskills-helper/scripts`)

| Script | Purpose |
|---|---|
| `Analyze-Resources.ps1` | Compact inventory of a resources folder |
| `Import-Staging.ps1` | Load CSVs raw into `stg_` tables (= SSMS Import Flat File, all nvarchar) for cleaning in SQL |
| `Import-Sql.ps1` | Import the TP MSSQL script into `.\SQLEXPRESS` |
| `Get-DbSchema.ps1` | Compact schema: columns, PK, FK, row counts |
| `New-Ef6Model.ps1` | Generate EF6 Code First classes + `Model1` from a DB |
| `New-WinFormsProject.ps1` | New WinForms + EF6 solution (offline), builds, opens VS |
| `New-AndroidProject.ps1` | New Compose + NavHost app (offline), copies TP images to drawable |
| `Build-Project.ps1` | MSBuild / dotnet / gradlew `--offline`, prints only errors |
| `Watch-VS.ps1` | **Watch mode**: drives your open Visual Studio (DTE) - new forms, tabs switching, code typed into the editor, controls appearing in the designer, build/run in VS. No mouse or keyboard |
| `Open-InIde.ps1` | Open a solution/file in Visual Studio or Android Studio |
| `Check-OfflineCache.ps1` | Which NuGet/Gradle versions are usable offline |
| `Inspect-Csv.ps1` | Finds CSV sabotage (zero-width/invisible chars, BOM, bad dates/numbers, case variants, duplicates, broken references) and gives the SQL fix |
| `Test-WinApp.ps1` | Drive a running WinForms app by control Name (click, type, select, read grids, MessageBoxes) - no mouse, works minimized |
| `Snap-Window.ps1` | PNG of one app window (not the whole screen), even behind other windows |
| `Test-Android.ps1` | Drive an Android app over adb on a windowless emulator: tap, type, read screen as text, logcat |

**Pure-code mode:** Claude never takes over your mouse, keyboard or screen. It writes files (your IDE
shows them live), builds with scripts, and tests the app with the scripts above.

Requirements: Windows, Visual Studio 2026 (18), SQL Server Express (`.\SQLEXPRESS`, Windows auth),
Android Studio + SDK 37, packages already in the local NuGet/Gradle caches.
