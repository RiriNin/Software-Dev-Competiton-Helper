<#
.SYNOPSIS
  Pure-code tester for a running WinForms app. Never moves the mouse or uses the user's keyboard;
  works with the window behind other windows. Controls are addressed by their designer Name
  (button1, textBox1, dataGridView1) - read via the WM_GETCONTROLNAME message WinForms supports -
  or by their visible text ("Login"). Output is compact text (far cheaper than screenshots).

.PARAMETER Exe   Path to the .exe. With -Start it (re)launches it; otherwise attaches to the running one.
.PARAMETER Do    Actions in order, one string separated by |  (or several arguments):
    tree                      list controls: type, Name, text/value, [disabled]/[hidden]
    click:<name|text>         press a button / checkbox / radio (safe if it opens a modal MessageBox)
    type:<name>=<text>        set a TextBox's text (fires TextChanged)
    select:<name>=<item>      choose a ComboBox item (fires SelectedIndexChanged)
    read:<name>               a control's text; DataGridView -> table (first -MaxRows rows)
    dialog                    read the open MessageBox / dialog text
    dialog:<button>           read it, then press OK / Yes / No / Cancel
    window:<title>            switch to another open form of the app (e.g. after a login opens Form2)
    wait:<seconds>
    close                     close the current form
.EXAMPLE
  Test-WinApp.ps1 -Exe C:\App\bin\Debug\App.exe -Start -Do "tree"
  Test-WinApp.ps1 -Exe C:\App\bin\Debug\App.exe -Do "type:textBox1=Admin|type:textBox2=Admin123|click:Login|dialog:OK|window:Main|tree"
#>
param(
    [Parameter(Mandatory)] [string]$Exe,
    [string[]]$Do = @('tree'),
    [switch]$Start,
    [switch]$Minimized,
    [int]$MaxRows = 30
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, Accessibility

if (-not ('WinDrv' -as [type])) {
Add-Type -ReferencedAssemblies Accessibility -TypeDefinition @'
using System; using System.Text; using System.Collections.Generic; using System.Threading;
using System.Runtime.InteropServices; using Accessibility;

public class Ctl { public IntPtr H; public IntPtr Parent; public string Name, Cls, Text; public bool Visible, Enabled; public int Depth; }

public static class WinDrv {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern uint RegisterWindowMessage(string s);
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, StringBuilder l);
    [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW")] static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
    delegate bool EnumProc(IntPtr h, IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint a, bool i, uint pid);
    [DllImport("kernel32.dll")] static extern IntPtr VirtualAllocEx(IntPtr p, IntPtr a, UIntPtr s, uint t, uint pr);
    [DllImport("kernel32.dll")] static extern bool VirtualFreeEx(IntPtr p, IntPtr a, UIntPtr s, uint t);
    [DllImport("kernel32.dll")] static extern bool ReadProcessMemory(IntPtr p, IntPtr a, byte[] b, UIntPtr s, out UIntPtr r);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid g, [MarshalAs(UnmanagedType.IUnknown)] out object o);

    static uint WM_GETCONTROLNAME = RegisterWindowMessage("WM_GETCONTROLNAME");

    public static string ControlName(IntPtr h) {
        uint pid; GetWindowThreadProcessId(h, out pid);
        IntPtr proc = OpenProcess(0x0008 | 0x0010 | 0x0020 | 0x0400, false, pid);   // VM_OPERATION|VM_READ|VM_WRITE|QUERY_INFORMATION
        if (proc == IntPtr.Zero) return "";
        IntPtr buf = VirtualAllocEx(proc, IntPtr.Zero, (UIntPtr)1024, 0x3000, 0x04);
        try {
            IntPtr r;
            SendMessageTimeout(h, WM_GETCONTROLNAME, (IntPtr)256, buf, 2, 2000, out r);
            byte[] b = new byte[512]; UIntPtr read;
            if (!ReadProcessMemory(proc, buf, b, (UIntPtr)512, out read)) return "";
            string s = Encoding.Unicode.GetString(b); int z = s.IndexOf('\0');
            return z >= 0 ? s.Substring(0, z) : s;
        } finally { VirtualFreeEx(proc, buf, UIntPtr.Zero, 0x8000); CloseHandle(proc); }
    }
    public static string Text(IntPtr h) {
        IntPtr r; IntPtr n = SendMessageTimeout(h, 0x000E, IntPtr.Zero, IntPtr.Zero, 2, 2000, out r);   // WM_GETTEXTLENGTH
        int len = (int)r.ToInt64(); if (len <= 0) return "";
        StringBuilder sb = new StringBuilder(len + 1); SendMessage(h, 0x000D, (IntPtr)(len + 1), sb); return sb.ToString();
    }
    public static string Cls(IntPtr h) { StringBuilder sb = new StringBuilder(256); GetClassName(h, sb, 256); return sb.ToString(); }

    public static List<IntPtr> TopWindows(int pid) {
        var list = new List<IntPtr>();
        EnumWindows((h, p) => { uint wp; GetWindowThreadProcessId(h, out wp); if (wp == pid && IsWindowVisible(h)) list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }
    // children in z/tab order, depth-first
    public static List<Ctl> Children(IntPtr root) { var l = new List<Ctl>(); Walk(root, 0, l); return l; }
    static void Walk(IntPtr parent, int depth, List<Ctl> l) {
        IntPtr c = GetWindow(parent, 5);   // GW_CHILD
        var kids = new List<IntPtr>();
        while (c != IntPtr.Zero) { kids.Add(c); c = GetWindow(c, 2); }   // GW_HWNDNEXT
        foreach (var k in kids) {
            l.Add(new Ctl { H = k, Parent = parent, Name = ControlName(k), Cls = Cls(k), Text = Text(k), Visible = IsWindowVisible(k), Enabled = IsWindowEnabled(k), Depth = depth });
            Walk(k, depth + 1, l);
        }
    }
    // MSAA default action (press button, toggle checkbox) on a worker thread; false = still running (modal opened)
    public static bool DoDefault(IntPtr h, int ms) {
        Exception err = null;
        var t = new Thread(() => {
            try {
                Guid g = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71"); object o;
                AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref g, out o);   // OBJID_CLIENT
                ((IAccessible)o).accDoDefaultAction(0);
            } catch (Exception e) { err = e; }
        });
        t.SetApartmentState(ApartmentState.STA); t.IsBackground = true; t.Start();
        bool done = t.Join(ms);
        if (err != null) throw err;
        return done;
    }
    public static void SetText(IntPtr h, string s) { SendMessage(h, 0x000C, IntPtr.Zero, s); }   // WM_SETTEXT
    public static bool SelectCombo(IntPtr h, string item) {
        int i = (int)SendMessage(h, 0x0158, (IntPtr)(-1), item).ToInt64();   // CB_FINDSTRINGEXACT
        if (i < 0) return false;
        SendMessage(h, 0x014E, (IntPtr)i, IntPtr.Zero);            // CB_SETCURSEL
        int id = GetDlgCtrlID(h);
        SendMessage(GetParent(h), 0x0111, (IntPtr)((1 << 16) | (id & 0xFFFF)), h);   // WM_COMMAND CBN_SELCHANGE
        return true;
    }
    public static string ComboText(IntPtr h) {
        int i = (int)SendMessage(h, 0x0147, IntPtr.Zero, IntPtr.Zero).ToInt64();   // CB_GETCURSEL
        if (i < 0) return Text(h);
        int len = (int)SendMessage(h, 0x0149, (IntPtr)i, IntPtr.Zero).ToInt64(); if (len < 0) return "";
        StringBuilder sb = new StringBuilder(len + 1); SendMessage(h, 0x0148, (IntPtr)i, sb); return sb.ToString();
    }
    public static void Click(IntPtr h) { PostMessage(h, 0x00F5, IntPtr.Zero, IntPtr.Zero); }   // BM_CLICK (native dialog buttons)
    public static void Close(IntPtr h) { PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero); }   // WM_CLOSE
}
'@
}

$procName = [IO.Path]::GetFileNameWithoutExtension($Exe)
if ($Start) {
    Get-Process $procName -ErrorAction SilentlyContinue | ForEach-Object { $_.CloseMainWindow() | Out-Null; if (-not $_.WaitForExit(3000)) { "note: old $procName still running (pid $($_.Id))" } }
    $style = if ($Minimized) { 'Minimized' } else { 'Normal' }
    $full = (Resolve-Path $Exe).Path
    $proc = Start-Process $full -WorkingDirectory (Split-Path $full) -WindowStyle $style -PassThru
} else {
    $proc = Get-Process $procName -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $proc) { throw "$procName is not running - add -Start." }
}

function Short($cls) {
    switch -regex ($cls) {
        'BUTTON' { 'Button' } 'EDIT' { 'TextBox' } 'COMBOBOX' { 'ComboBox' } 'LISTBOX' { 'ListBox' } 'STATIC' { 'Label' }
        'RichEdit' { 'RichTextBox' } 'SysDateTimePick' { 'DateTimePicker' } 'SysListView' { 'ListView' } 'SysTreeView' { 'TreeView' }
        'msctls_updown|UPDOWN' { 'NumericUpDown' } 'SysTabControl' { 'TabControl' } '#32770' { 'Dialog' }
        'WindowsForms10\.Window\.8' { 'Panel/Control' } 'WindowsForms10\.Window' { 'Control' } default { $cls }
    }
}
function Forms { @([WinDrv]::TopWindows($proc.Id) | Where-Object { [WinDrv]::Cls($_) -ne '#32770' -and [WinDrv]::Text($_) -ne '' }) }
for ($i = 0; $i -lt 60 -and -not (Forms); $i++) { Start-Sleep -Milliseconds 500; $proc.Refresh(); if ($proc.HasExited) { throw "$procName exited (crash on start? exit code $($proc.ExitCode))" } }
$form = Forms | Select-Object -First 1
if (-not $form) { throw "No window for $procName after 30s." }

function Find-Ctl([string]$key) {
    # retry: right after a click the app may be busy (e.g. first EF query) and not answer name requests
    for ($i = 0; $i -lt 10; $i++) {
        $all = [WinDrv]::Children($script:form)
        $c = $all | Where-Object { $_.Name -eq $key } | Select-Object -First 1
        if (-not $c) { $c = $all | Where-Object { $_.Text -eq $key -and $_.Visible } | Select-Object -First 1 }
        if ($c) { return $c }
        Start-Sleep -Milliseconds 700
    }
    throw "Control '$key' not found (use 'tree')."
}
function Grid-Element($c) { [System.Windows.Automation.AutomationElement]::FromHandle($c.H) }
function Read-Grid($c) {
    $TS = [System.Windows.Automation.TreeScope]; $T = [System.Windows.Automation.Condition]::TrueCondition
    $el = Grid-Element $c
    $out = @(); $n = 0
    foreach ($r in $el.FindAll($TS::Children, $T)) {
        $rn = $r.Current.Name
        if ($rn -eq 'Top Row') {
            $out += (($r.FindAll($TS::Children, $T) | ForEach-Object { $_.Current.Name } | Where-Object { $_ -and $_ -ne 'Top Left Header Cell' }) -join ' | ')
            continue
        }
        if ($rn -notmatch '^Row \d+') { continue }
        $n++
        if ($n -gt $MaxRows) { continue }
        $cells = foreach ($cell in $r.FindAll($TS::Children, $T)) {
            if ($cell.Current.Name -match '^Row \d+$') { continue }
            $o = $null
            if ($cell.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$o)) { $o.Current.Value } else { $cell.Current.Name }
        }
        $out += ($cells -join ' | ')
    }
    if ($n -gt $MaxRows) { $out += "... ($($n - $MaxRows) more)" }
    $out + "($n rows)"
}
function Get-Dialog {
    for ($i = 0; $i -lt 12; $i++) {
        $d = [WinDrv]::TopWindows($proc.Id) | Where-Object { [WinDrv]::Cls($_) -eq '#32770' } | Select-Object -First 1
        if ($d) { return $d }
        Start-Sleep -Milliseconds 250
    }
    $null
}

$Do = @($Do | ForEach-Object { $_ -split '\|' } | Where-Object { $_ })
"[$procName pid $($proc.Id)] form: '$([WinDrv]::Text($form))'"
foreach ($a in $Do) {
    $verb, $arg = $a.Split(':', 2)
    try {
        switch ($verb) {
            'tree' {
                foreach ($c in [WinDrv]::Children($form)) {
                    $type = Short $c.Cls
                    if ($c.Cls -match 'SCROLLBAR' -or ($c.Cls -match '^Edit$' -and -not $c.Name)) { continue }   # skip internals
                    $val = switch ($type) {
                        'ComboBox' { " = '$([WinDrv]::ComboText($c.H))'" }
                        'TextBox' { " = '$($c.Text)'" }
                        default { if ($c.Text) { " '$($c.Text)'" } else { '' } }
                    }
                    if ($c.Name -match 'dataGridView|DataGridView' -or $c.Text -eq 'DataGridView') {
                        $type = 'DataGridView'; $rows = @((Grid-Element $c).FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.Name -match '^Row \d+' }).Count
                        $val = " ($rows rows)"
                    }
                    $flags = @(); if (-not $c.Enabled) { $flags += 'disabled' }; if (-not $c.Visible) { $flags += 'hidden' }
                    ('  ' * $c.Depth) + "$type $($c.Name)$val$(if ($flags) { ' [' + ($flags -join ',') + ']' })"
                }
            }
            'click' {
                $c = Find-Ctl $arg
                if (-not $c.Enabled) { "click ${arg}: DISABLED"; break }
                $done = [WinDrv]::DoDefault($c.H, 3000)
                "click ${arg}: " + $(if ($done) { 'ok' } else { 'ok - a modal dialog is open (use dialog)' })
            }
            'type' {
                $n, $v = $arg.Split('=', 2); $c = Find-Ctl $n
                [WinDrv]::SetText($c.H, $v); "type ${n}: '$([WinDrv]::Text($c.H))'"
            }
            'select' {
                $n, $v = $arg.Split('=', 2); $c = Find-Ctl $n
                if ([WinDrv]::SelectCombo($c.H, $v)) { "select ${n}: '$([WinDrv]::ComboText($c.H))'" } else { "select ${n}: item '$v' not found" }
            }
            'read' {
                $c = Find-Ctl $arg
                if ($c.Name -match 'dataGridView' -or $c.Text -eq 'DataGridView') { "read ${arg}:"; Read-Grid $c | ForEach-Object { "  $_" } }
                elseif ((Short $c.Cls) -eq 'ComboBox') { "read ${arg}: '$([WinDrv]::ComboText($c.H))'" }
                else { "read ${arg}: '$($c.Text)'" }
            }
            'dialog' {
                $d = Get-Dialog
                if (-not $d) { 'dialog: none open'; break }
                $kids = [WinDrv]::Children($d)
                $texts = $kids | Where-Object { $_.Cls -eq 'Static' -and $_.Text } | ForEach-Object Text
                "dialog '$([WinDrv]::Text($d))': $($texts -join ' / ')"
                if ($arg) {
                    $b = $kids | Where-Object { $_.Cls -eq 'Button' -and ($_.Text -replace '&', '') -eq $arg } | Select-Object -First 1
                    if (-not $b) { throw "no '$arg' button (buttons: $(($kids | Where-Object Cls -eq 'Button' | ForEach-Object { $_.Text -replace '&','' }) -join ', '))" }
                    [WinDrv]::Click($b.H); Start-Sleep -Milliseconds 300; "  pressed $arg"
                }
            }
            'window' {
                $w = Forms | Where-Object { [WinDrv]::Text($_) -like "*$arg*" } | Select-Object -First 1
                if (-not $w) { throw "no form titled '$arg' (open: $((Forms | ForEach-Object { [WinDrv]::Text($_) }) -join ', '))" }
                $script:form = $w; "form: '$([WinDrv]::Text($w))'"
            }
            'wait' { Start-Sleep -Seconds ([double]$arg) }
            'close' { [WinDrv]::Close($form); 'closed' }
            default { "unknown action '$a'" }
        }
    } catch { "ERROR ${a}: $($_.Exception.Message)" }
    Start-Sleep -Milliseconds 200
}
