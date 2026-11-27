# Runs INSIDE Visual Studio (sent by Watch-VS.ps1 through the Package Manager Console host).
# Reads designer commands from $wshCmd, drives the real WinForms designer, writes results to $wshOut.
# Every designer call runs on VS's UI thread (Control.Invoke), exactly as if done with the Toolbox/Properties window.
$log = New-Object System.Collections.ArrayList
try {
if (-not ('WshDesigner2' -as [type])) {
Add-Type -ReferencedAssemblies System.Design, System.Windows.Forms, System.Drawing, System.Core -TypeDefinition @'
using System; using System.Linq; using System.Collections.Generic; using System.ComponentModel; using System.ComponentModel.Design;
using System.Drawing.Design; using System.Windows.Forms;

public static class WshDesigner2 {
    static T OnUi<T>(IDesignerHost h, Func<T> f) {
        var root = (Control)h.RootComponent;
        if (root.InvokeRequired) return (T)root.Invoke(f);
        return f();
    }
    static Type FindType(string name) {
        var t = typeof(Control).Assembly.GetType("System.Windows.Forms." + name, false, true);
        if (t != null) return t;
        foreach (var a in AppDomain.CurrentDomain.GetAssemblies()) { try { t = a.GetType(name, false, true); if (t != null) return t; } catch { } }
        throw new Exception("type not found: " + name);
    }
    public static IComponent Find(IDesignerHost h, string name) {
        var c = h.Container.Components[name];
        if (c == null) throw new Exception("no component named " + name);
        return c;
    }
    // = double-click the item in the Toolbox: control is created, parented, selected
    public static string Place(IDesignerHost h, string typeName, string name, string parent) {
        return OnUi(h, () => {
            var t = FindType(typeName);
            var before = new HashSet<IComponent>(h.Container.Components.Cast<IComponent>());
            ((IToolboxUser)h.GetDesigner(h.RootComponent)).ToolPicked(new ToolboxItem(t));   // drop on the form
            var made = h.Container.Components.Cast<IComponent>().Where(x => !before.Contains(x)).ToList();
            var c = made.FirstOrDefault(x => t.IsInstanceOfType(x)) ?? made.FirstOrDefault();
            if (c == null) throw new Exception("designer did not create " + typeName);
            if (!string.IsNullOrEmpty(name) && c.Site.Name != name) TypeDescriptor.GetProperties(c)["Name"].SetValue(c, name);
            if (!string.IsNullOrEmpty(parent)) Reparent(h, (Control)c, (Control)Find(h, parent));       // = drag it into the panel/groupbox
            Select(h, c);
            return c.Site.Name;
        });
    }
    // move a control into a container the way the designer does (serializer then writes groupBox1.Controls.Add)
    static void Reparent(IDesignerHost h, Control c, Control parent) {
        var ccs = (IComponentChangeService)h.GetService(typeof(IComponentChangeService));
        var oldP = c.Parent;
        var pdNew = TypeDescriptor.GetProperties(parent)["Controls"];
        var pdOld = TypeDescriptor.GetProperties(oldP)["Controls"];
        using (var tr = h.CreateTransaction("Move " + c.Name)) {
            ccs.OnComponentChanging(oldP, pdOld); ccs.OnComponentChanging(parent, pdNew);
            parent.Controls.Add(c);
            c.Location = new System.Drawing.Point(10, 20);
            ccs.OnComponentChanged(oldP, pdOld, null, null); ccs.OnComponentChanged(parent, pdNew, null, null);
            tr.Commit();
        }
    }
    // = smart tag -> Edit Columns: keep only the listed columns (by DataPropertyName), in that order
    public static string Columns(IDesignerHost h, string gridName, string keep) {
        return OnUi(h, () => {
            var g = (DataGridView)Find(h, gridName);
            var want = keep.Split(',').Select(x => x.Trim()).Where(x => x != "").ToList();
            var ccs = (IComponentChangeService)h.GetService(typeof(IComponentChangeService));
            var pd = TypeDescriptor.GetProperties(g)["Columns"];
            using (var tr = h.CreateTransaction("Edit Columns")) {
                ccs.OnComponentChanging(g, pd);
                foreach (var col in g.Columns.Cast<DataGridViewColumn>().ToList())
                    if (!want.Contains(col.DataPropertyName)) { g.Columns.Remove(col); h.DestroyComponent(col); }
                for (int i = 0; i < want.Count; i++) {
                    var col = g.Columns.Cast<DataGridViewColumn>().FirstOrDefault(x => x.DataPropertyName == want[i]);
                    if (col != null) col.DisplayIndex = i;
                }
                ccs.OnComponentChanged(g, pd, null, null);
                tr.Commit();
            }
            Select(h, g);
            return gridName + " columns: " + string.Join(", ", g.Columns.Cast<DataGridViewColumn>().OrderBy(x => x.DisplayIndex).Select(x => x.Name));
        });
    }
    public static string Select(IDesignerHost h, IComponent c) {
        var s = (ISelectionService)h.GetService(typeof(ISelectionService));
        s.SetSelectedComponents(new object[] { c }, SelectionTypes.Replace);
        return c.Site.Name;
    }
    public static string SelectByName(IDesignerHost h, string name) { return OnUi(h, () => Select(h, Find(h, name))); }
    // = type a value in the Properties window. "@name" = reference another component (DataSource=@bindingSource1)
    public static string Set(IDesignerHost h, string name, string prop, string value) {
        return OnUi(h, () => {
            var c = Find(h, name);
            Select(h, c);
            var p = TypeDescriptor.GetProperties(c)[prop];
            if (p == null) throw new Exception(name + " has no property " + prop);
            object v;
            if (value.StartsWith("@")) v = Find(h, value.Substring(1));
            else if (value.StartsWith("typeof:")) v = FindType(value.Substring(7));
            else if (p.PropertyType == typeof(string)) v = value.Replace("\\n", "\r\n");
            else v = p.Converter.ConvertFromInvariantString(value);
            p.SetValue(c, v);
            return name + "." + prop + " = " + value;
        });
    }
    // = double-click the event in the Properties window (lightning): creates/hooks the handler in the .cs file
    public static string Event(IDesignerHost h, string name, string evt, string handler) {
        return OnUi(h, () => {
            var c = Find(h, name);
            Select(h, c);
            var ebs = (IEventBindingService)h.GetService(typeof(IEventBindingService));
            var e = TypeDescriptor.GetEvents(c)[evt];
            if (e == null) throw new Exception(name + " has no event " + evt);
            ebs.GetEventProperty(e).SetValue(c, handler);
            return name + "." + evt + " -> " + handler;
        });
    }
    public static string Delete(IDesignerHost h, string name) {
        return OnUi(h, () => { h.DestroyComponent(Find(h, name)); return "deleted " + name; });
    }
}
'@
}
    $h = $null; $win = $null; $doc = $null
    foreach ($line in [IO.File]::ReadAllLines($wshCmd)) {
        if (-not $line.Trim()) { continue }
        $f = $line.Split([char]9)   # tab separated
        try {
            switch ($f[0]) {
                'form' {
                    $item = $dte.Solution.FindProjectItem($f[1])
                    $win = $item.Open('{7651A702-06E5-11D1-8EBD-00A0C90F26EA}'); $win.Activate()
                    $h = $win.Object; $doc = $item.Document
                    if (-not $h) { throw "no designer for $($f[1])" }
                    [void]$log.Add("form: $([IO.Path]::GetFileName($f[1]))")
                }
                'place'  { [void]$log.Add("placed " + [WshDesigner2]::Place($h, $f[1], $f[2], $f[3])) }
                'select' { [void]$log.Add("selected " + [WshDesigner2]::SelectByName($h, $f[1])) }
                'set'    { [void]$log.Add("set " + [WshDesigner2]::Set($h, $f[1], $f[2], $f[3])) }
                'event'  { [void]$log.Add("event " + [WshDesigner2]::Event($h, $f[1], $f[2], $f[3])); $win.Activate() }
                'delete' { [void]$log.Add([WshDesigner2]::Delete($h, $f[1])) }
                'columns' { [void]$log.Add([WshDesigner2]::Columns($h, $f[1], $f[2])) }
                'props'  { $dte.ExecuteCommand('View.PropertiesWindow'); $win.Activate() }
                'save'   { $doc.Save(); [void]$log.Add('saved') }
                'sleep'  { Start-Sleep -Milliseconds ([int]$f[1]) }
            }
        } catch { [void]$log.Add("ERROR $($f[0]) $($f[1]): $($_.Exception.InnerException.Message) $($_.Exception.Message)") }
    }
} catch { [void]$log.Add("ERROR runner: $($_.Exception.Message)") }
[void]$log.Add('DONE')
[IO.File]::WriteAllLines($wshOut, [string[]]$log)
