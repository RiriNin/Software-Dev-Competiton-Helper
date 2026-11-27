# Analyzing a Test Project (TP)

## What a TP folder usually contains

| File | Meaning |
|---|---|
| `TP_SessionN-X.pdf` | The task. Usually **scanned images**: title, objective, deliverables table, ERD, screen mockups, business rules. |
| `mssql.sql` / `*_MSSQL.sql` | Schema + seed data. Always use the MSSQL one (ignore `mysql.sql`). |
| `*.csv` | Data to import **by hand in SSMS** (often sabotaged: invisible chars, bad dates, duplicates - the cleaning IS a requirement). Run `Inspect-Csv.ps1`. |
| images (`.png`/`.jpg`) | Assets to show in the UI. Android: copy into `res/drawable` (lowercase, `[a-z0-9_]`, no spaces). Desktop: copy to output (`Copy if newer`) or `Resources.resx`. |
| `*.zip` / `*Api*` / `*.exe` | A provided server/API/proxy to consume. Run it, then probe endpoints. |
| `*documentation*.pdf` | API docs: base URL, auth (login -> token), endpoints, payload shapes. |
| `*marking_scheme*.xlsx` | How points are given. Use it to prioritize. |

## Steps

1. `Analyze-Resources.ps1 -Path <folder>` - inventory, CSV headers/row counts, SQL tables, image sizes,
   and whether the DB already exists on `.\SQLEXPRESS`.
2. Read every TP PDF fully. Read API docs PDFs. For `.docx` prefer the `.pdf` twin.
3. `Import-Sql.ps1 -SqlFile <mssql.sql>` (skips if DB exists unless `-Force`), then
   `Get-DbSchema.ps1 -Database <Db>` for the compact schema (columns, PK, FK, row counts).
4. If an API is provided: start it, call each documented endpoint once with `Invoke-RestMethod`,
   note real response shapes (they often differ from the docs - trust the real response).
5. Decide the project type(s): Desktop (WinForms+EF6), Web API (ASP.NET Core+EF Core),
   Mobile (Compose+NavHost, usually consuming the API you build or one provided).
6. Write `ANALYSIS.md` next to where the solution will live, using the template below.
7. Show the user the requirement checklist + plan. Ask about anything ambiguous
   (unclear rule, conflicting mockup vs text, missing data). Then build.

## Reading the TP carefully - common traps

- Exact texts: titles, button captions, column headers, message box texts, date formats
  (`dd/MM/yyyy`, `dd MMM yyyy`), number formats (`F2`, currency). Copy them literally.
- Sort orders and tie-breakers ("then by country, then by age desc").
- Fixed "today" dates in the TP (e.g. age calculated at 1 Aug 2025) - do not use `DateTime.Now` then.
- Validation rules: required fields, email format, unique values, ranges, "cannot delete when used".
- Login: hard-coded credentials in the TP vs a Users table; role-based screens.
- "Show top N", paging (Previous/Next), search/filter combos with an "All" option.
- Import/clear buttons: "clear before import", duplicate handling, success count message.
- Images referenced by filename in DB columns -> map to the provided image files.
- Mobile: which API base URL/port, which screens, back navigation, empty states.

## ANALYSIS.md template

```markdown
# <Project title> - Analysis

**Type:** Desktop WinForms+EF6 | Web API | Android Compose   **DB:** <name> on .\SQLEXPRESS
**Session/TP:** <file>   **Time budget:** <if stated>

## Requirements (from TP - tick when verified working)
- [ ] R1 <screen/feature> - <exact rule, exact texts>
- [ ] R2 ...

## Screens
| Screen | Controls / layout | Data | Actions |
|---|---|---|---|

## Data model
<table: key columns, FKs, row counts - only what the features use>

## API endpoints (built or consumed)
| Method | Route | Input | Output | Notes |

## Assets
<image -> where it is used>

## Business rules & calculations
<formulas, sort orders, fixed dates, rounding>

## Traps / edge cases
- ...

## Build plan (functionality first)
1. Project + DB model
2. ...
```
