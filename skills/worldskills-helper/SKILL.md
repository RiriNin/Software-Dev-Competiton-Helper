---
name: worldskills-helper
description: WorldSkills Software Application Development (IT Software Solutions for Business) practice helper. Use when the user gives a test project / resources folder (TP PDF, .sql, .csv, images, API zip) and wants it analyzed and built "the Nin way" - WinForms + EF6, ASP.NET Core Web API, or Android Jetpack Compose with NavHost - visibly in Visual Studio / Android Studio so they can watch and learn the tricks. Triggers - "analyze this test project", "build this TP", "worldskills", "competition helper", "session 1/2/3 project".
---

# WorldSkills Competition Helper

Practice partner for WorldSkills Software Application Development. AI is **banned at the
real competition**, so the goal here is twofold:

1. **Make the system work** - functionality first, every requirement in the TP, judged like the marking scheme.
2. **Teach the tricks** - build it *visibly* in the IDE, one small step at a time, and log every
   step as the manual IDE clicks the user would do (`TRICKS.md`), so they can repeat it alone.

Scripts live in `scripts/` next to this file (call them with `powershell -ExecutionPolicy Bypass -File`).
`$S` below means this skill's folder.

## Hard rules

- **User style, always.** Read the matching reference before writing code:
  - WinForms / EF6 desktop -> `references/style-winforms-ef6.md`
  - ASP.NET Core Web API -> `references/style-api.md`
  - Android Compose -> `references/style-android.md`
- **No new dependencies.** The competition PC is offline. Allowed only:
  desktop = EntityFramework 6.5.1 (+ Newtonsoft.Json only if the TP has an API to call);
  API = EF Core SqlServer + Swashbuckle (same versions as the user's projects);
  Android = Compose BOM, material3, `material-icons-extended`, `navigation-compose`.
  No Retrofit/OkHttp/Gson/Coil/Dapper/AutoMapper. HTTP on Android = `URL(...).readText()` + `org.json`.
  Run `scripts/Check-OfflineCache.ps1` when unsure a version is cached.
- **Functionality over polish.** Build order: DB/model -> data loads -> core features -> validation
  and messages -> layout matching the TP screenshots -> extras. Never spend time on styling
  before every required feature works.
- **Token-light.** Prefer script output (compact text) over screenshots. Screenshot only to
  verify a finished screen, at `scale: 0.5`. Never read `bin/`, `obj/`, `build/`, `.gradle/`.

## Workflow

### 1. Analyze (always first)

Follow `references/analyze.md`. In short:

```powershell
powershell -ExecutionPolicy Bypass -File "$S/scripts/Analyze-Resources.ps1" -Path "<resources folder>"
```

Then read the TP PDF(s) yourself (scanned images - read the whole PDF without `pages` when
it has <= 10 pages; poppler is not installed). Import the SQL and dump the schema:

```powershell
powershell -ExecutionPolicy Bypass -File "$S/scripts/Import-Sql.ps1" -SqlFile "<mssql.sql>"
powershell -ExecutionPolicy Bypass -File "$S/scripts/Get-DbSchema.ps1" -Database "<DbName>"
```

Write `ANALYSIS.md` in the project folder (template in `references/analyze.md`): project type,
every requirement as a checkbox, screens, tables, endpoints, assets, business rules,
traps/edge cases, and the build plan. **Show the user the requirement list and plan, and ask
anything ambiguous before building.**

### 2. Set up the visible IDE

Follow `references/visible-ide.md`. Scaffold (only if no project exists yet):

```powershell
# WinForms + EF6 (.NET Framework 4.8.1, classic csproj, packages.config) - opens in VS
powershell -ExecutionPolicy Bypass -File "$S/scripts/New-WinFormsProject.ps1" -Name "<Name>" -Dir "<parent dir>" -Database "<DbName>"
# Android Compose + NavHost - opens in Android Studio
powershell -ExecutionPolicy Bypass -File "$S/scripts/New-AndroidProject.ps1" -Name "<Name>" -Dir "<parent dir>"
```

For EF6 models generate wizard-identical "Code First from database" classes instead of writing them by hand:

```powershell
powershell -ExecutionPolicy Bypass -File "$S/scripts/New-Ef6Model.ps1" -Database "<DbName>" -ProjectDir "<dir with .csproj>" -Namespace "<Name>.Models"
```

For the Web API, use `dotnet ef dbcontext scaffold` as described in `references/style-api.md`.

### 3. Build in small visible steps

For each requirement in `ANALYSIS.md`, in plan order:

1. Write/edit the file(s) for **one** small step (e.g. "add the login controls", "bind the grid").
   For WinForms forms, edit `X.Designer.cs` the way the designer would (see style reference) so the
   form visibly updates in the VS designer.
2. Bring it on screen: `scripts/Open-InIde.ps1 -Path <file>` (VS jumps to the file in code view -
   the user presses Shift+F7 for the designer; Android Studio opens the file).
3. Append the step to `TRICKS.md` (format in `references/visible-ide.md`): what was done, and the
   **exact manual IDE steps** (Toolbox, Properties, Data Sources, smart tags, shortcuts) to do it by hand.
4. After each feature, build: `scripts/Build-Project.ps1 -Path <sln/slnx/csproj or android dir>`
   (prints only errors). Fix errors before moving on.
5. Tick the requirement in `ANALYSIS.md`.

### 4. Run and verify

- Desktop: run the built exe, then use computer-use (the running app is full-tier: click + type)
  to walk through the feature once; one `scale: 0.5` screenshot per screen.
- API: `dotnet run`, then hit endpoints with `Invoke-RestMethod` (text, cheap); Swagger only if asked.
- Android: `Build-Project.ps1` then install/run via Android Studio's Run button (computer-use click)
  or `adb install`. Emulator reaches the PC API at `http://10.0.2.2:<port>`.
- Re-check every `ANALYSIS.md` checkbox against the TP before saying it is done. Report honestly
  what works, what does not, and what was skipped.

### 5. Wrap up

Summarize for the user: features done, `TRICKS.md` highlights worth practicing by hand, and the
fastest manual path for the parts that took longest. Do not commit the competition project unless asked.

## Computer-use notes (important)

Visual Studio and Android Studio are granted at **click tier** only (no typing, keys, right-click,
drag-drop) and clicking them is fragile and screenshot-hungry. So: never drive the IDE by clicks for
coding or building - write files (IDE auto-reloads) and build with `Build-Project.ps1`. Use
computer-use only for (a) at most one screenshot to confirm the IDE opened, (b) testing the RUNNING
app (WinForms exe / emulator are full tier: click + type). Never work around the IDE tier limits.

Tested on this PC (2026-11-27): driving the VS designer by clicks failed. `open_application "Visual
Studio"` launches a NEW instance instead of focusing the open one, clicks land during splash/layout
shifts, the same solution open twice makes Solution Explorer unresponsive, and focus often sits on
the desktop shell. ~12 screenshots never reached the designer. Do not use `open_application` for VS
or Android Studio - open things with `Open-InIde.ps1` only.
