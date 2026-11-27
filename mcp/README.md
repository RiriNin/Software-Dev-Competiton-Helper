# worldskills-helper MCP server

Zero-dependency Node.js MCP server (stdio). It exposes the skill's scripts as 17 tools for any MCP client.
Requires Windows, Node.js, and on this PC: Visual Studio, SQL Server Express (`.\SQLEXPRESS`), Android SDK.
Agents should call `get_guide` first (workflow + rules).

Path below = `C:\Users\geosa\Documents\Development\SoftwareDevHelper\mcp\server.js` (use your clone path).

| Client | Setup |
|---|---|
| Claude Code | `claude mcp add --scope user worldskills -- node C:\path\to\mcp\server.js` |
| Claude Desktop | `%APPDATA%\Claude\claude_desktop_config.json`: `{"mcpServers":{"worldskills":{"command":"node","args":["C:\\path\\to\\mcp\\server.js"]}}}` |
| Codex | `codex mcp add worldskills -- node C:\path\to\mcp\server.js` |
| Cursor | `.cursor/mcp.json`: same JSON as Claude Desktop |
| VS Code (Copilot) | `.vscode/mcp.json`: `{"servers":{"worldskills":{"type":"stdio","command":"node","args":["C:\\path\\to\\mcp\\server.js"]}}}` |
| Gemini CLI | `~/.gemini/settings.json`: `{"mcpServers":{"worldskills":{"command":"node","args":["C:\\path\\to\\mcp\\server.js"]}}}` |

Tools: get_guide, analyze_resources, inspect_csv, import_sql, import_staging, run_sql, get_db_schema,
new_winforms_project, new_ef6_model, new_android_project, build_project, open_in_ide, check_offline_cache,
watch_vs, test_winapp, snap_window (returns an image), test_android.

Smoke test: `node mcp/test-client.js check_offline_cache` or `node mcp/test-client.js calls.json`.
Only one agent should drive Visual Studio (`watch_vs`) at a time.
