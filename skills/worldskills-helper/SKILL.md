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
- **Speed-programming code.** The goal is finishing inside the time limit. Write the shortest code that
  works, the way a competitor types it: designer + BindingSource, EF built-ins, inline LINQ. No helper
  classes, generic utilities, defensive checks or abstractions the TP does not ask for. Use built-ins
  first, e.g. grid header sorting = bind `new ObservableCollection<T>(list).ToBindingList()` (EF6), never a
  custom sort helper. If a feature needs more than ~15 lines, look for the built-in way first.
- **CSV data is imported in SSMS, never by app code.** That is how the competitor does it. Stage with
  `Import-Staging.ps1` (= SSMS Import Flat File, all nvarchar(MAX)), then write `clean_import.sql`
  (`INSERT ... SELECT` with `TRIM`, `REPLACE(x, NCHAR(8203), '')`, `TRY_CAST`, `SET IDENTITY_INSERT ON`
  to keep CSV ids). The app only reads the clean tables.
- **Functionality over polish.** Build order: DB/model -> data loads -> core features -> validation
  and messages -> layout matching the TP screenshots -> extras. Never spend time on styling
  before every required feature works.
- **Pure code - never use the user's laptop.** Do NOT use computer-use (screenshots, mouse,
  keyboard) unless the user explicitly asks. Write files, build with scripts, and test the running
  app with `Test-WinApp.ps1` / `Test-Android.ps1` (text output, no mouse, window can be minimized
  or the emulator windowless). The user watches the IDE update live on their own.
- **Token-light.** Prefer text output. Images only via `Snap-Window.ps1` / `shot:` when layout must be
  checked against the TP mockup. Never read `bin/`, `obj/`, `build/`, `.gradle/`.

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

**Always run the CSV trap inspector** when the TP has CSV files (competitions sabotage them:
zero-width spaces inside numbers, BOMs, NBSP, bad dates, case variants, duplicates, broken references):

```powershell
powershell -ExecutionPolicy Bypass -File "$S/scripts/Inspect-Csv.ps1" -Path "<resources folder>"
```
Put every trap in `ANALYSIS.md` with its SQL handling, and in `TRICKS.md` explain how to spot it by hand in SSMS
(`LEN()`, `UNICODE(SUBSTRING(...))`). Then import (after `Import-Sql.ps1` created the schema):

```powershell
powershell -ExecutionPolicy Bypass -File "$S/scripts/Import-Staging.ps1" -Path "<resources folder>" -Database "<DbName>"
sqlcmd -S .\SQLEXPRESS -E -C -b -i "<project>\clean_import.sql"     # the script the user can also run in SSMS
```
`clean_import.sql`: one `INSERT ... SELECT` per table in FK order, `SET IDENTITY_INSERT <t> ON/OFF` around
tables whose CSV has the id, cleaning expressions from Inspect-Csv, a count check, `DROP TABLE stg_...`.
Example: `templates/examples/ph_clean_import.sql`.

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

**WinForms = WATCH MODE (default).** The user watches it happen in their open Visual Studio: tabs switch,
code is typed into the editor, controls appear in the designer, VS builds. `Watch-VS.ps1` drives VS through
its automation API (DTE) - no mouse, no keystrokes. Never write project files directly with the Write tool
while VS has the solution open; write the next version to a **stage folder** (scratchpad) and let
`Watch-VS.ps1 write:` type the difference into VS.

1. One small step at a time (e.g. "login controls", "bind the grid", "Save handler").
2. **Forms are built in the REAL designer, live** (the user sees each control appear, get selected, and its
   values change in the Properties window; VS writes Designer.cs itself - never hand-write Designer.cs in watch mode):
   ```powershell
   $W = "$S/scripts/Watch-VS.ps1"; $P = "<dir with .csproj>"
   powershell -ExecutionPolicy Bypass -File $W -Project $P -Pace 450 -Do (@(
     'newform:Login',                                             # Project -> Add -> Form
     'set:Login.Text=Login - PHVM', 'set:Login.ClientSize=520, 310',
     'place:GroupBox=groupBox1', 'set:groupBox1.Text=Login', 'set:groupBox1.Location=140, 40', 'set:groupBox1.Size=240, 230',
     'place:TextBox=textBox1@groupBox1', 'set:textBox1.Location=20, 42',
     'place:Button=button1@groupBox1', 'set:button1.Text=Login',
     'place:BindingSource=vendorBindingSource', 'set:vendorBindingSource.DataSource=typeof:PHVMngt.Models.Vendor',
     'set:dataGridView1.DataSource=@vendorBindingSource',         # grid columns are generated like the smart tag
     'columns:dataGridView1=Name,Specialty', 'set:nameDataGridViewTextBoxColumn.HeaderText=Vendor',   # Edit Columns
     'event:button1.Click=button1_Click'                          # handler stub appears in Login.cs
   ) -join '|')
   powershell -ExecutionPolicy Bypass -File $W -Project $P -Do "write:Login.cs=<stage>\Login.cs|build"   # type the handler bodies
   ```
   Code files: write the new full version to `<stage>\<File>`, then `write:` types only the changed lines.
   Other files (models, Nin.cs): `add:<file>` once it exists on disk, then `write:`.
   Needs the NuGet Package Manager in VS (default): designer commands run inside VS through its Package
   Manager Console host. The first call opens that console - normal.
3. Append the step to `TRICKS.md` (format in `references/visible-ide.md`): the **exact manual IDE steps**
   (Toolbox, Properties, Data Sources, smart tags, shortcuts) to do it by hand.
4. `build` (inside VS) after each feature; fix errors (printed from the Error List) before moving on.
5. Tick the requirement in `ANALYSIS.md`.

Fast mode (user says "no need to watch"): write files directly and use `Build-Project.ps1`.
Android Studio has no equivalent API: write files, `Open-InIde.ps1 -Ide studio`, `Build-Project.ps1`.

### 4. Run and verify (pure code)

**Desktop (WinForms)** - `Test-WinApp.ps1` drives the app by control Name via window messages and
accessibility; never moves the mouse; works minimized:

```powershell
powershell -ExecutionPolicy Bypass -File "$S/scripts/Test-WinApp.ps1" -Exe "<bin\Debug\App.exe>" -Start -Minimized -Do "tree"
powershell -ExecutionPolicy Bypass -File "$S/scripts/Test-WinApp.ps1" -Exe "<exe>" -Do "type:textBox1=Admin|type:textBox2=Admin123|click:Login|dialog:OK|window:Admin|read:dataGridView1"
```
Actions: `tree`, `click:<name|text>`, `type:<name>=<text>`, `select:<combo>=<item>`, `read:<name>`
(grids come back as a table), `row:<grid>=<n>` (select data row n), `dialog[:Yes|No|OK]` (MessageBox text),
`window:<title>`, `wait:<s>`, `close`. Repeated names inside user controls: path `card3/button1`
(give each UserControl instance a unique `Name` at runtime, e.g. `"card" + id`). Use paths like
`panel1/label3` whenever a name could exist twice. Verify numbers against SQL with `sqlcmd`.
Test every validation message and every button the TP mentions. Close the app before rebuilding.
Not drivable (check by hand, say so): column-header sort clicks, DateTimePicker values, password masking,
double-click on grid rows. A posted click on a Label/UserControl raises MouseDown but NOT Click when the
window is covered - handle selection on MouseDown.
Layout check only when needed: `Snap-Window.ps1 -Process <App> -Scale 0.6` (window only, not minimized).

**Android** - `Test-Android.ps1` over adb; emulator with no window:

```powershell
powershell -ExecutionPolicy Bypass -File "$S/scripts/Test-Android.ps1" -Headless -Do "boot|install:<app-debug.apk>|launch:<package>|screen"
powershell -ExecutionPolicy Bypass -File "$S/scripts/Test-Android.ps1" -Do "type:#1=Admin|type:#2=Admin123|key:BACK|tap:LOGIN|wait:2|screen|logcat"
```
Actions: `boot`, `install`, `launch`, `screen` (text), `tap:<text>`, `type:<#n|label>=<text>`,
`key:BACK`, `wait`, `shot:<png>`, `logcat` (crashes), `stop`, `kill` (shut emulator when done).
`key:BACK` after typing closes the keyboard so buttons below are reachable. Toasts are not visible to
`screen` - prefer on-screen messages, or check with `shot:`. Emulator reaches the PC API at `http://10.0.2.2:<port>`.

**API** - `dotnet run` in the background, then `Invoke-RestMethod` each endpoint.

Re-check every `ANALYSIS.md` checkbox against the TP before saying it is done. Report honestly
what works, what does not, and what was skipped.

### 5. Wrap up

Summarize for the user: features done, `TRICKS.md` highlights worth practicing by hand, and the
fastest manual path for the parts that took longest. Do not commit the competition project unless asked.

## Why no computer-use (important)

The user wants their laptop left alone, and the pure-code scripts above cover building and testing.
If the user explicitly asks for computer-use anyway: Visual Studio / Android Studio are click-only
there (no typing, keys, right-click, drag) - never work around that.

Tested on this PC (2026-11-27): driving the VS designer by clicks failed. `open_application "Visual
Studio"` launches a NEW instance instead of focusing the open one, clicks land during splash/layout
shifts, the same solution open twice makes Solution Explorer unresponsive, and focus often sits on
the desktop shell. ~12 screenshots never reached the designer. Do not use `open_application` for VS
or Android Studio - open things with `Open-InIde.ps1` only.
