// Minimal MCP client to smoke-test server.js: node mcp/test-client.js [toolName jsonArgs | calls.json ([[name, args], ...])]
'use strict';
const { spawn } = require('child_process');
const path = require('path');
const srv = spawn(process.execPath, [path.join(__dirname, 'server.js')], { stdio: ['pipe', 'pipe', 'inherit'] });
let buf = '', next = 1; const waiting = {};
srv.stdout.on('data', (d) => {
  buf += d; let i;
  while ((i = buf.indexOf('\n')) >= 0) { const line = buf.slice(0, i); buf = buf.slice(i + 1); const m = JSON.parse(line); if (waiting[m.id]) { waiting[m.id](m); delete waiting[m.id]; } }
});
const call = (method, params) => new Promise((res) => { const id = next++; waiting[id] = res; srv.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n'); });
const short = (s, n = 900) => (s.length > n ? s.slice(0, n) + `\n... (${s.length} chars)` : s);

(async () => {
  const init = await call('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'test', version: '1' } });
  console.log('initialize ->', init.result.serverInfo, 'protocol', init.result.protocolVersion);
  srv.stdin.write(JSON.stringify({ jsonrpc: '2.0', method: 'notifications/initialized' }) + '\n');
  const list = await call('tools/list', {});
  console.log(`tools/list -> ${list.result.tools.length} tools: ${list.result.tools.map((t) => t.name).join(', ')}`);
  const calls = !process.argv[2] ? [] : process.argv[2].endsWith('.json') ? JSON.parse(require('fs').readFileSync(process.argv[2], 'utf8')) : [[process.argv[2], JSON.parse(process.argv[3] || '{}')]];
  for (const [name, args] of calls) {
    const t0 = Date.now();
    const r = await call('tools/call', { name, arguments: args });
    if (r.error) { console.log(`${name} -> JSON-RPC error`, r.error); continue; }
    console.log(`\n=== ${name} (${((Date.now() - t0) / 1000).toFixed(1)}s, isError=${r.result.isError})`);
    for (const c of r.result.content) console.log(c.type === 'text' ? short(c.text) : `[${c.type} ${c.mimeType}, ${c.data.length} base64 chars]`);
  }
  srv.stdin.end();
})();
