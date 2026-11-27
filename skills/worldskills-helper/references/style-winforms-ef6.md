# Style: WinForms (.NET Framework 4.8.1) + EF6 6.5.1

Derived from the user's projects (Singapore, S5 Lyon, MarathonSkills2015, PH_Additional).
Write code the way the user writes it - short, direct, no extra layers.

## Project shape

```
<Name>/
  <Name>.slnx
  <Name>/
    <Name>.csproj          classic (non-SDK) csproj, packages.config, net481
    App.config             EF6 section + connection string "Model1"
    packages.config        EntityFramework 6.5.1
    Program.cs             Application.Run(new Form1())
    Nin.cs                 static helpers: public static Model1 db = new Model1();
    Models/ (or mod/)      EF6 Code First from database: Model1.cs + one class per table
    Form1.cs / Form1.Designer.cs / Form1.resx
    Properties/DataSources/*.datasource   object data sources for BindingSources
```

## Rules

- **One shared context:** `Nin.db` (static `Model1`). Use it everywhere: `Nin.db.Participants.ToList()`,
  `Nin.db.SaveChanges()`. No repositories, no DI, no async unless calling an API.
- Connection string in App.config named `Model1`:
  `data source=.\SQLEXPRESS;initial catalog=<Db>;user id=sa;password=ad;trustservercertificate=True;MultipleActiveResultSets=True;App=EntityFramework`
  (or `integrated security=True` instead of user/password when sa is not set up).
- Default control names are fine (`button1`, `textBox1`, `label5`, `comboBox1`) - the user does this.
  Rename only when a form has so many that it gets confusing.
- Data shown through **BindingSource** (`xxxBindingSource`) bound to grids/combos/textboxes; load with
  `xxxBindingSource.DataSource = Nin.db.Xs.OrderBy(...).ToList();` in a `Reload()` method.
- Extra view-model rows (computed columns for a grid) go as small POCO classes next to the entity, e.g.
  `public class ResultRows { public int Rank {get;set;} ... }` plus a `.datasource` file so the designer can bind it.
- Validation first, then early `return`:
  `if (string.IsNullOrWhiteSpace(textBox1.Text)) { MessageBox.Show("Please insert a data first"); return; }`
- Wrap imports / risky operations in `try { ... } catch (Exception ex) { MessageBox.Show("..." + ex.Message); }`.
- CSV import: `Microsoft.VisualBasic.FileIO.TextFieldParser` with `SetDelimiters(",")`,
  `HasFieldsEnclosedInQuotes = true` (reference `Microsoft.VisualBasic`). Parse with `TryParse`, skip bad rows,
  report counts in a MessageBox.
- Clear-and-reopen trick for resetting a form:
  ```csharp
  void ReForm() { var f = new Form1(); this.Hide(); f.FormClosed += (s, a) => this.Close(); f.ShowDialog(); }
  ```
- Open another form: `new AddEditForm(item).ShowDialog(); Reload();`
- Images from the output folder: `Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "images", name)`,
  `pictureBox1.Load(path)` / `Image.FromFile(path)`. Set the image files to *Copy if newer*.
- Calling an API from desktop: static `HttpClient` in `Nin` with `BaseAddress`, generic
  `get<T>(string end)` using Newtonsoft `JsonConvert.DeserializeObject<T>`, token login stored in a
  static field (see S5 Lyon `Nin.cs` pattern below).
- Eager load navigation for grids: `Nin.db.Participants.Include("Country1").ToList()`.
- Ranking with ties: walk the sorted list, keep last score + rank (`if (r.Score < ss) { sr = rank; ss = r.Score; }`).

## Known WinForms traps (learned building PH Additional)

- `Binding` FormatString (`"Vendor: {0}"`) is ignored for **string** values -> use `label.DataBindings[0].Format += (s, e) => e.Value = "Vendor: " + e.Value;`
- Sorting by header click does nothing on a grid bound to `List<T>` -> handle `ColumnHeaderMouseClick` (see `Nin.Sortable` below).
- Labels on a UserControl swallow clicks -> wire `MouseDown` of the card AND each label to the same handler.
- Do not name a method `Select(...)` on a Form/UserControl (hides `Control.Select`) -> `SelectVendor(...)`.
- `form.DrawToBitmap` includes the title bar -> draw `Width x Height`, crop the client rect via `PointToScreen(Point.Empty)`.
- A form taller than the screen gets shrunk -> report forms <= ~900 px tall.
- PDF without libraries: `PrintDocument` + `PrinterName = "Microsoft Print to PDF"`, `PrintToFile = true`,
  `PrintFileName = path`, `PrintController = new StandardPrintController()` (no dialogs).
- Months on charts: group by `new DateTime(y, m, 1)`, order by it, label with `ToString("MMM yyyy")`.
- Computed columns for cards/stats: `[NotMapped]` properties in a separate `partial class` file (never edit generated model files).
- CSV import: `Clean()` + `InvariantCulture` + Dictionary(csvId -> entity). See `Nin.Import` in the PH example:
  `C:\Users\geosa\Documents\ITSSB_Activities\Claude\PHVMngt`.

```csharp
public static void Sortable(DataGridView g)   // in Nin.cs
{
    string last = null; var asc = true;
    g.ColumnHeaderMouseClick += (s, e) =>
    {
        var col = g.Columns[e.ColumnIndex];
        var bs = g.DataSource as BindingSource;
        var list = (bs != null ? bs.DataSource : g.DataSource) as IList;
        if (list == null || list.Count == 0 || string.IsNullOrEmpty(col.DataPropertyName)) return;
        var type = list[0].GetType(); var prop = type.GetProperty(col.DataPropertyName); if (prop == null) return;
        asc = last == col.DataPropertyName ? !asc : true; last = col.DataPropertyName;
        var items = asc ? list.Cast<object>().OrderBy(x => prop.GetValue(x)) : list.Cast<object>().OrderByDescending(x => prop.GetValue(x));
        var typed = (IList)Activator.CreateInstance(typeof(List<>).MakeGenericType(type));
        foreach (var x in items.ToList()) typed.Add(x);
        if (bs != null) bs.DataSource = typed; else g.DataSource = typed;
        foreach (DataGridViewColumn c in g.Columns) c.HeaderCell.SortGlyphDirection = SortOrder.None;
        col.HeaderCell.SortGlyphDirection = asc ? SortOrder.Ascending : SortOrder.Descending;
    };
}
```

## Nin.cs patterns

```csharp
public class Nin
{
    public static Model1 db = new Model1();
}
```

With an API to consume:

```csharp
public class Nin
{
    private static readonly HttpClient httpClient = new HttpClient() { BaseAddress = new Uri("http://localhost:5000/api/v1/") };
    static string token = "";

    static async Task Login()
    {
        var r = await httpClient.PostAsync("auth/login", new StringContent(JsonConvert.SerializeObject(new { username = "staff", password = "..." }), Encoding.UTF8, "application/json"));
        token = JObject.Parse(await r.Content.ReadAsStringAsync())["accessToken"].ToString();
        httpClient.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", token);
    }

    public static async Task<T> get<T>(string end)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(token)) await Login();
            return JsonConvert.DeserializeObject<T>(await httpClient.GetStringAsync(end));
        }
        catch { MessageBox.Show("Can't connect to api!"); return default; }
    }

    public static Model1 db = new Model1();
}
```

## Writing Designer.cs so the VS designer shows it

The designer only understands the exact generated shape. Follow it strictly:

```csharp
partial class Form1
{
    private System.ComponentModel.IContainer components = null;
    protected override void Dispose(bool disposing) { if (disposing && (components != null)) components.Dispose(); base.Dispose(disposing); }

    private void InitializeComponent()
    {
        this.components = new System.ComponentModel.Container();
        this.button1 = new System.Windows.Forms.Button();
        this.dataGridView1 = new System.Windows.Forms.DataGridView();
        this.participantBindingSource = new System.Windows.Forms.BindingSource(this.components);
        ((System.ComponentModel.ISupportInitialize)(this.dataGridView1)).BeginInit();
        ((System.ComponentModel.ISupportInitialize)(this.participantBindingSource)).BeginInit();
        this.SuspendLayout();
        //
        // button1
        //
        this.button1.Location = new System.Drawing.Point(12, 12);
        this.button1.Name = "button1";
        this.button1.Size = new System.Drawing.Size(75, 23);
        this.button1.TabIndex = 0;
        this.button1.Text = "Import";
        this.button1.UseVisualStyleBackColor = true;
        this.button1.Click += new System.EventHandler(this.button1_Click);
        //
        // dataGridView1
        //
        this.dataGridView1.AutoGenerateColumns = false;   // only when columns are declared
        this.dataGridView1.DataSource = this.participantBindingSource;
        ...
        //
        // participantBindingSource
        //
        this.participantBindingSource.DataSource = typeof(Ns.Models.Participant);
        //
        // Form1
        //
        this.AutoScaleDimensions = new System.Drawing.SizeF(6F, 13F);
        this.AutoScaleMode = System.Windows.Forms.AutoScaleMode.Font;
        this.ClientSize = new System.Drawing.Size(800, 450);
        this.Controls.Add(this.dataGridView1);
        this.Controls.Add(this.button1);
        this.Name = "Form1";
        this.Text = "Form1";
        this.Load += new System.EventHandler(this.Form1_Load);
        ((System.ComponentModel.ISupportInitialize)(this.dataGridView1)).EndInit();
        ((System.ComponentModel.ISupportInitialize)(this.participantBindingSource)).EndInit();
        this.ResumeLayout(false);
        this.PerformLayout();
    }

    private System.Windows.Forms.Button button1;
    private System.Windows.Forms.DataGridView dataGridView1;
    private System.Windows.Forms.BindingSource participantBindingSource;
}
```

- Full type names (`System.Windows.Forms.X`), `this.` prefix, no lambdas, no `var`, no logic.
- Every event handler referenced must exist in `Form1.cs` (`private void button1_Click(object sender, EventArgs e)`), or the designer breaks.
- Grid columns: `DataGridViewTextBoxColumn` with `DataPropertyName`, `HeaderText`, `Name` like
  `nameDataGridViewTextBoxColumn`, added via `this.dataGridView1.Columns.AddRange(new System.Windows.Forms.DataGridViewColumn[] { ... });`
- TextBox binding: `this.textBox1.DataBindings.Add(new System.Windows.Forms.Binding("Text", this.attendeeBindingSource, "FullName", true));`
- ComboBox lookup: `DataSource`, `DisplayMember`, `ValueMember`, plus
  `DataBindings.Add(new System.Windows.Forms.Binding("SelectedValue", this.attendeeBindingSource, "CategoryId", true));`
- Add one `.datasource` file under `Properties/DataSources/` for each class bound in the designer
  (format below) and add it to the csproj as `<None Include="Properties\DataSources\Ns.Models.X.datasource" />`:
  ```xml
  <?xml version="1.0" encoding="utf-8"?>
  <GenericObjectDataSource DisplayName="X" Version="1.0" xmlns="urn:schemas-microsoft-com:xml-msdatasource">
     <TypeInfo>Ns.Models.X, AssemblyName, Version=1.0.0.0, Culture=neutral, PublicKeyToken=null</TypeInfo>
  </GenericObjectDataSource>
  ```
- If the user reports a designer error page after an edit, ask them for the error text, fix
  Designer.cs, and note the cause in TRICKS.md.
