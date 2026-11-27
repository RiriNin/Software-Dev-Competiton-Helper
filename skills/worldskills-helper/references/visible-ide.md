> **Watch mode:** `scripts/Watch-VS.ps1` (DTE automation) is the default for WinForms - see SKILL.md step 3.
> With it, VS updates the .csproj itself (`add:` / `newform:`), so the reload prompts below do not happen.

# Visible IDE mode (token-light)

The user wants to **watch** the system being built in Visual Studio / Android Studio and learn
the tricks. Screenshots and pixel-clicking are expensive (each screenshot costs a lot of tokens,
and the IDEs are click-only for computer-use anyway), so this mode uses:

| Need | Cheap way (do this) | Expensive way (avoid) |
|---|---|---|
| Put code in the IDE | `Watch-VS.ps1 write:` types the changed lines into VS's editor (DTE) | Typing with computer-use (blocked anyway) |
| Show the user the file | `Watch-VS.ps1 open:` / `designer:` (tab switches) | Clicking through Solution Explorer |
| Place controls / BindingSources | `write:X.Designer.cs` then `designer:X.cs` - the controls appear in the designer | Drag from Toolbox (blocked) |
| Build | `Watch-VS.ps1 build` (inside VS, errors as text) or `Build-Project.ps1` | Click Build + screenshot the Error List |
| Verify a screen | `Test-WinApp.ps1` / `Test-Android.ps1` (text, no mouse) | Screenshots + clicking the screen |

## One-time setup (ask the user to do it once, by hand)

Visual Studio -> Tools -> Options -> Environment -> Documents:
- [x] Detect when file is changed outside the environment
- [x] **Reload modified files unless there are unsaved changes** (no prompt on every write)

Android Studio -> Settings -> Appearance & Behavior -> System Settings:
- [x] Sync external changes (on frame activation / periodically)

## Session start

1. Open the solution/project visibly once:
   - VS: `Open-InIde.ps1 -Path <x.slnx or x.sln>` (starts VS if not running)
   - Android Studio: `Open-InIde.ps1 -Path <project dir> -Ide studio`
2. Tell the user it is open (no screenshot needed - the script reports it). They watch the IDE themselves.

## Per step

1. Write the code for ONE small step.
2. Old-style `.csproj` (WinForms .NET Framework): new `.cs` files must be added as
   `<Compile Include=...>` entries. **Batch** csproj edits (add all known files at once) because each
   csproj change makes VS ask to reload the project - click "Reload All" (click tier is allowed).
   Forms need three entries:
   ```xml
   <Compile Include="LoginForm.cs"><SubType>Form</SubType></Compile>
   <Compile Include="LoginForm.Designer.cs"><DependentUpon>LoginForm.cs</DependentUpon></Compile>
   <EmbeddedResource Include="LoginForm.resx"><DependentUpon>LoginForm.cs</DependentUpon></EmbeddedResource>
   ```
   (a `.resx` can be the minimal one from `templates/winforms-ef6/Form1.resx`).
3. `Open-InIde.ps1 -Path <file>` - VS jumps to the file in **code view** (`devenv /edit` always opens code).
   For form steps, tell the user "press Shift+F7 on Form1 to see the designer" (or keep the designer tab
   open: an already-open designer tab re-renders after Designer.cs changes once VS reloads the file).
   Do not spend screenshots/clicks trying to open the designer yourself - IDE clicking through
   computer-use is fragile (focus often lands on the desktop shell) and costs a screenshot per action.
4. Append to `TRICKS.md`.

## TRICKS.md format

```markdown
## Step 7 - Bind participants grid
**Did:** added participantBindingSource (DataSource = typeof(Participant)), dataGridView1.DataSource = it,
loaded in Form1_Load with `participantBindingSource.DataSource = Nin.db.Participants.ToList();`
**By hand (competition):**
1. Build once (Ctrl+Shift+B) so the class shows up.
2. Drag DataGridView from Toolbox -> smart tag (small arrow) -> Choose Data Source ->
   Add Project Data Source -> Object -> tick Participant -> Finish.
3. In Form1_Load: `participantBindingSource.DataSource = Nin.db.Participants.ToList();`
4. Remove unwanted columns: smart tag -> Edit Columns.
**Time saver:** Ctrl+. on a red squiggle adds the missing `using`.
```

Keep each entry short. Always include keyboard shortcuts and the exact menu path.

## Common manual tricks to mention when relevant

- EF6 model: Project -> Add -> New Item -> Data -> ADO.NET Entity Data Model -> *Code First from database*
  -> New Connection (`.\SQLEXPRESS`, SQL auth `sa`) -> pick tables -> name `Model1`.
  (Agent shortcut: `New-Ef6Model.ps1` generates the same classes.)
- Object data source: Data Sources window (Shift+Alt+D) -> Add New Data Source -> Object.
- Master/detail: bind the detail grid's BindingSource to the master BindingSource + navigation property
  (DataMember = "Orders").
- ComboBox lookup: DataSource = categoryBindingSource, DisplayMember = "Name", ValueMember = "CategoryId",
  SelectedValue bound to the FK of the current record.
- BindingNavigator for Previous/Next record paging; `bindingSource.MoveNext()` / `MovePrevious()`.
- Event handlers: select control -> Properties -> lightning icon -> double-click the event.
- Tab order: View -> Tab Order. Anchor/Dock in Properties for resizable forms.
- Android: Alt+Enter imports, `Ctrl+Alt+L` reformat, Logcat filter `package:mine`, live templates `comp`.
- Android Studio "Resource Manager" -> drag images into drawable (renames for you).
- SQL: SSMS -> right-click table -> Select Top 1000 to check imported data quickly.

## Running and testing the app (pure code - see SKILL.md step 4)

- WinForms: `Test-WinApp.ps1 -Exe <exe> -Start -Minimized -Do "tree|..."`. Controls by designer Name.
- Close the app before the next build (`-Do close`): a running exe locks the output and the build fails.
- Android: `Test-Android.ps1 -Headless -Do "boot|install:<apk>|launch:<pkg>|screen"`; `kill` when done.
- Never use computer-use for this unless the user asks.
