#!/usr/bin/env node
// WorldSkills Helper - MCP server (stdio). Zero dependencies: plain Node.js, works offline.
// Exposes the worldskills-helper PowerShell scripts as MCP tools so any MCP client
// (Claude Code / Desktop, Codex, Cursor, VS Code Copilot, Gemini CLI, ...) can use them.
'use strict';
const { spawn, spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const readline = require('readline');

const ROOT = path.resolve(__dirname, '..');
const SKILL = path.join(ROOT, 'skills', 'worldskills-helper');
const SCRIPTS = path.join(SKILL, 'scripts');
const VERSION = '1.0.0';
const SUPPORTED = ['2025-06-18', '2025-03-26', '2024-11-05'];

// ---------------------------------------------------------------- helpers
function ps(script, args, timeoutMs = 600000) {
  // run a skill script with named parameters; args = [['-Name', value], ['-Switch']]
  const argv = ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(SCRIPTS, script)];
  for (const a of args) {
    if (a.length === 1) argv.push(a[0]);
    else if (a[1] !== undefined && a[1] !== null && a[1] !== '') argv.push(a[0], String(a[1]));
  }
  return new Promise((resolve) => {
    const p = spawn('powershell.exe', argv, { windowsHide: true });
    let out = '', err = '';
    p.stdout.on('data', (d) => (out += d));
    p.stderr.on('data', (d) => (err += d));
    const t = setTimeout(() => { p.kill(); err += `\n(timed out after ${timeoutMs / 1000}s)`; }, timeoutMs);
    p.on('close', (code) => {
      clearTimeout(t);
      const text = (out + (err.trim() ? '\n[stderr]\n' + err : '')).trim() || '(no output)';
      resolve({ text, isError: code !== 0 });
    });
  });
}
const acts = (a) => (Array.isArray(a) ? a.join('|') : a);           // ['click:Save','dialog:OK'] -> "click:Save|dialog:OK"
const sw = (on, name) => (on ? [[name]] : []);
const str = (description) => ({ type: 'string', description });
const num = (description) => ({ type: 'number', description });
const bool = (description) => ({ type: 'boolean', description });
const list = (description) => ({ type: 'array', items: { type: 'string' }, description });
const obj = (properties, required = []) => ({ type: 'object', properties, required });

// ---------------------------------------------------------------- tools
const TOOLS = [
  {
    name: 'get_guide',
    description: 'START HERE. Returns the WorldSkills helper workflow and rules (speed-programming code, CSV import in SSMS, live Visual Studio watch mode, testing without the mouse) or a style/reference guide. topic: workflow | winforms | api | android | analyze | visible-ide | ph-example-sql.',
    inputSchema: obj({ topic: str('workflow (default), winforms, api, android, analyze, visible-ide, ph-example-sql') }),
    run: async ({ topic = 'workflow' }) => {
      const files = {
        workflow: path.join(SKILL, 'SKILL.md'),
        winforms: path.join(SKILL, 'references', 'style-winforms-ef6.md'),
        api: path.join(SKILL, 'references', 'style-api.md'),
        android: path.join(SKILL, 'references', 'style-android.md'),
        analyze: path.join(SKILL, 'references', 'analyze.md'),
        'visible-ide': path.join(SKILL, 'references', 'visible-ide.md'),
        'ph-example-sql': path.join(SKILL, 'templates', 'examples', 'ph_clean_import.sql'),
      };
      const f = files[topic];
      if (!f) return { text: `unknown topic '${topic}'. Topics: ${Object.keys(files).join(', ')}`, isError: true };
      let text = fs.readFileSync(f, 'utf8');
      if (topic === 'workflow') {
        text = text.replace(/^---[\s\S]*?---\s*/, '') +
          '\n\n## Using this through MCP\nThe PowerShell commands above are available as tools of this server: ' +
          'analyze_resources, inspect_csv, import_sql, import_staging, run_sql, get_db_schema, new_winforms_project, new_ef6_model, ' +
          'new_android_project, build_project, open_in_ide, check_offline_cache, watch_vs, test_winapp, snap_window, test_android. ' +
          'Actions for watch_vs / test_winapp / test_android are passed as a list of strings (same syntax as -Do).\n';
      }
      return { text };
    },
  },
  {
    name: 'analyze_resources',
    description: 'Compact inventory of a test-project resources folder: documents, archives/APIs, CSV headers and row counts (flags invisible characters), SQL scripts (database, tables, whether imported), images with sizes.',
    inputSchema: obj({ path: str('resources folder') }, ['path']),
    run: (a) => ps('Analyze-Resources.ps1', [['-Path', a.path]]),
  },
  {
    name: 'inspect_csv',
    description: 'Find CSV sabotage: zero-width/invisible chars (exact code points), BOM, extra spaces, empty values, bad numbers/dates, mixed date formats, currency symbols, case variants, duplicates, wrong column counts, references missing in another CSV. Each trap comes with the SQL/SSMS fix.',
    inputSchema: obj({ path: str('CSV file or folder'), examples: num('examples per trap (default 3)') }, ['path']),
    run: (a) => ps('Inspect-Csv.ps1', [['-Path', a.path], ['-Examples', a.examples]]),
  },
  {
    name: 'import_sql',
    description: 'Run a test-project MSSQL script against .\\SQLEXPRESS (Windows auth). Skips if the database exists unless force=true (drops and recreates).',
    inputSchema: obj({ sqlFile: str('path to mssql.sql'), database: str('database name if the script has no CREATE DATABASE/USE'), force: bool('drop and re-import') }, ['sqlFile']),
    run: (a) => ps('Import-Sql.ps1', [['-SqlFile', a.sqlFile], ['-Database', a.database], ...sw(a.force, '-Force')]),
  },
  {
    name: 'import_staging',
    description: 'Load CSV files RAW into staging tables stg_<file> (all NVARCHAR(MAX)) - same as SSMS Import Flat File with all columns nvarchar(MAX). Then clean + copy with run_sql (INSERT ... SELECT).',
    inputSchema: obj({ path: str('CSV file or folder'), database: str('target database') }, ['path', 'database']),
    run: (a) => ps('Import-Staging.ps1', [['-Path', a.path], ['-Database', a.database]]),
  },
  {
    name: 'run_sql',
    description: 'Run T-SQL on .\\SQLEXPRESS with Windows auth via sqlcmd: a query or a .sql file (e.g. the clean_import.sql the user can also run in SSMS). Returns the result text.',
    inputSchema: obj({ database: str('database (default master)'), query: str('T-SQL text'), file: str('path to a .sql file instead of query') }),
    run: async (a) => {
      if (!a.query && !a.file) return { text: 'give query or file', isError: true };
      const argv = ['-S', '.\\SQLEXPRESS', '-E', '-C', '-b', '-W', '-s', ' | ', '-d', a.database || 'master'];
      if (a.file) argv.push('-i', a.file); else argv.push('-Q', a.query);
      const r = spawnSync('sqlcmd', argv, { encoding: 'utf8', windowsHide: true, timeout: 600000 });
      if (r.error) return { text: 'sqlcmd failed: ' + r.error.message, isError: true };
      return { text: ((r.stdout || '') + (r.stderr || '')).trim() || '(no output)', isError: r.status !== 0 };
    },
  },
  {
    name: 'get_db_schema',
    description: 'Compact schema of a SQL Server database: tables with row counts, columns (type, nullable, PK, identity) and foreign keys.',
    inputSchema: obj({ database: str('database name') }, ['database']),
    run: (a) => ps('Get-DbSchema.ps1', [['-Database', a.database]]),
  },
  {
    name: 'new_winforms_project',
    description: 'Create a WinForms (.NET Framework 4.8.1) + EF6 6.5.1 solution in the user style, offline (EF6 from the local NuGet cache), optionally generate the EF6 model from a database, build, and open it in Visual Studio.',
    inputSchema: obj({ name: str('project name'), dir: str('parent folder'), database: str('database for the EF6 model (optional)'), noOpen: bool('do not open Visual Studio') }, ['name', 'dir']),
    run: (a) => ps('New-WinFormsProject.ps1', [['-Name', a.name], ['-Dir', a.dir], ['-Database', a.database], ...sw(a.noOpen, '-NoOpen')]),
  },
  {
    name: 'new_ef6_model',
    description: 'Generate EF6 "Code First from database" classes (same shape as the VS wizard: Model1 + one class per table, Country1-style navigation names) and add them to the .csproj + App.config.',
    inputSchema: obj({ database: str('database'), projectDir: str('folder with the .csproj'), namespace: str('e.g. MyApp.Models') }, ['database', 'projectDir', 'namespace']),
    run: (a) => ps('New-Ef6Model.ps1', [['-Database', a.database], ['-ProjectDir', a.projectDir], ['-Namespace', a.namespace]]),
  },
  {
    name: 'new_android_project',
    description: 'Create an Android Jetpack Compose + Navigation Compose (NavHost) project from the offline template, copy TP images into res/drawable with valid names, build, open in Android Studio.',
    inputSchema: obj({ name: str('e.g. MobileFood'), dir: str('parent folder'), images: str('folder with TP images (optional)'), noBuild: bool('skip build'), noOpen: bool('do not open Android Studio') }, ['name', 'dir']),
    run: (a) => ps('New-AndroidProject.ps1', [['-Name', a.name], ['-Dir', a.dir], ['-Images', a.images], ...sw(a.noBuild, '-NoBuild'), ...sw(a.noOpen, '-NoOpen')]),
  },
  {
    name: 'build_project',
    description: 'Build a .sln/.slnx/.csproj (MSBuild or dotnet) or an Android project folder (gradlew --offline). Prints only errors + the output exe/apk path.',
    inputSchema: obj({ path: str('solution/project file or Android project folder') }, ['path']),
    run: (a) => ps('Build-Project.ps1', [['-Path', a.path]]),
  },
  {
    name: 'open_in_ide',
    description: 'Open a solution/file in Visual Studio (or a project/file in Android Studio with ide=studio).',
    inputSchema: obj({ path: str('file, solution or Android project folder'), ide: str('auto (default) | vs | studio') }, ['path']),
    run: (a) => ps('Open-InIde.ps1', [['-Path', a.path], ['-Ide', a.ide]]),
  },
  {
    name: 'check_offline_cache',
    description: 'List package versions usable OFFLINE from the local NuGet and Gradle caches (EF6, EF Core, Swashbuckle, navigation-compose, material icons, ...).',
    inputSchema: obj({}),
    run: () => ps('Check-OfflineCache.ps1', []),
  },
  {
    name: 'watch_vs',
    description: 'WATCH MODE - drives the user\'s OPEN Visual Studio so they see the work happen (pure code: no mouse/keyboard). Actions run in order: newform:<Name> | designer:<Form.cs> | open:<file> | ' +
      'place:<Type>=<name>[@<parent>] (Toolbox drop) | set:<name>.<Prop>=<value> (Properties window; @comp = component reference, typeof:<Type>) | ' +
      'event:<name>.<Event>=<handler> | columns:<grid>=<Prop1,Prop2> | select:<name> | delete:<name> | write:<file>=<staged full file> (types only the changed lines) | ' +
      'add:<file>[@<parent.cs>] | build | run | stop | wait:<s>. Paths relative to project. Never hand-write Designer.cs in watch mode.',
    inputSchema: obj({ project: str('folder with the .csproj'), actions: list('actions, e.g. ["newform:Login","place:Button=button1","set:button1.Text=Login","build"]'), pace: num('ms between designer steps (default 500)'), delay: num('ms per typed line (default 35)') }, ['project', 'actions']),
    run: (a) => ps('Watch-VS.ps1', [['-Project', a.project], ['-Do', acts(a.actions)], ['-Pace', a.pace], ['-Delay', a.delay]], 1800000),
  },
  {
    name: 'test_winapp',
    description: 'Drive a running WinForms app without the mouse (works minimized): tree | click:<name|text> | type:<name>=<text> | select:<combo>=<item> | read:<name> (grids as tables) | row:<grid>=<n> | ' +
      'dialog[:OK|Yes|No] | window:<title> | wait:<s> | close. Repeated names in user controls: card3/button1. start=true (re)launches the exe.',
    inputSchema: obj({ exe: str('path to the .exe'), actions: list('actions in order'), start: bool('launch/relaunch the exe first'), minimized: bool('start minimized'), maxRows: num('rows per grid read (default 30)') }, ['exe', 'actions']),
    run: (a) => ps('Test-WinApp.ps1', [['-Exe', a.exe], ['-Do', acts(a.actions)], ...sw(a.start, '-Start'), ...sw(a.minimized, '-Minimized'), ['-MaxRows', a.maxRows]]),
  },
  {
    name: 'snap_window',
    description: 'PNG of ONE app window (not the whole screen), even when it is behind other windows. Use only when layout must be checked; prefer test_winapp tree.',
    inputSchema: obj({ process: str('process name, e.g. PHVMngt'), title: str('window title part (optional)'), scale: num('0.1-1 (default 0.6)') }, ['process']),
    run: async (a) => {
      const out = path.join(require('os').tmpdir(), `wsh-snap-${Date.now()}.png`);
      const r = await ps('Snap-Window.ps1', [['-Process', a.process], ['-Title', a.title], ['-Out', out], ['-Scale', a.scale || 0.6]]);
      if (r.isError || !fs.existsSync(out)) return r;
      const data = fs.readFileSync(out).toString('base64'); fs.unlinkSync(out);
      return { content: [{ type: 'text', text: r.text }, { type: 'image', data, mimeType: 'image/png' }] };
    },
  },
  {
    name: 'test_android',
    description: 'Drive an Android app over adb, emulator can run with no window: boot[:avd] | install:<apk> | launch:<package> | screen (screen as text) | tap:<text> | tapxy:<x>,<y> | ' +
      'type:<#n|label>=<text> | key:<BACK|ENTER|HOME> | wait:<s> | shot:<png> | logcat | stop:<package> | kill.',
    inputSchema: obj({ actions: list('actions in order'), headless: bool('boot the emulator without a window') }, ['actions']),
    run: (a) => ps('Test-Android.ps1', [['-Do', acts(a.actions)], ...sw(a.headless, '-Headless')], 900000),
  },
];

const INSTRUCTIONS =
  'WorldSkills Software Application Development practice helper for this Windows PC (Visual Studio, SQL Server Express, Android SDK). ' +
  'Call get_guide first and follow it: speed-programming code, CSV import via SSMS-style staging + SQL, live Visual Studio watch mode (watch_vs), ' +
  'and testing the running app with test_winapp/test_android - never with mouse/screen control. Only one agent should drive Visual Studio at a time.';

// ---------------------------------------------------------------- JSON-RPC over stdio (newline-delimited)
const send = (msg) => process.stdout.write(JSON.stringify(msg) + '\n');
const reply = (id, result) => send({ jsonrpc: '2.0', id, result });
const fail = (id, code, message) => send({ jsonrpc: '2.0', id, error: { code, message } });

async function handle(msg) {
  const { id, method, params = {} } = msg;
  const isRequest = id !== undefined && id !== null;
  try {
    switch (method) {
      case 'initialize': {
        const v = SUPPORTED.includes(params.protocolVersion) ? params.protocolVersion : SUPPORTED[0];
        return reply(id, { protocolVersion: v, capabilities: { tools: { listChanged: false } }, serverInfo: { name: 'worldskills-helper', version: VERSION }, instructions: INSTRUCTIONS });
      }
      case 'ping': return reply(id, {});
      case 'tools/list':
        return reply(id, { tools: TOOLS.map(({ name, description, inputSchema }) => ({ name, description, inputSchema })) });
      case 'tools/call': {
        const tool = TOOLS.find((t) => t.name === params.name);
        if (!tool) return fail(id, -32602, `unknown tool: ${params.name}`);
        const r = await tool.run(params.arguments || {});
        return reply(id, { content: r.content || [{ type: 'text', text: r.text }], isError: !!r.isError });
      }
      default:
        if (isRequest) return fail(id, -32601, `method not found: ${method}`);   // notifications are ignored
    }
  } catch (e) {
    if (isRequest) reply(id, { content: [{ type: 'text', text: 'server error: ' + (e && e.stack || e) }], isError: true });
  }
}

let pending = 0, closing = false;
const run = (m) => { pending++; handle(m).finally(() => { if (--pending === 0 && closing) process.exit(0); }); };
readline.createInterface({ input: process.stdin }).on('line', (line) => {
  if (!line.trim()) return;
  let msg;
  try { msg = JSON.parse(line); } catch { return fail(null, -32700, 'parse error'); }
  if (Array.isArray(msg)) msg.forEach(run); else run(msg);
});
process.stdin.on('end', () => { closing = true; if (pending === 0) process.exit(0); });   // finish running tools first
