import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { setTimeout as delay } from 'node:timers/promises';
import { Client, StreamableHTTPClientTransport } from '@modelcontextprotocol/client';

const port = 18765;
const base = 'http://127.0.0.1:' + port;
const child = spawn(process.execPath, ['studio/scripts/project-mcp-http-server.js'], {
  cwd: process.cwd(),
  env: { ...process.env, PROJECT_MCP_PORT: String(port) },
  stdio: ['ignore', 'ignore', 'pipe']
});
let stderr = '';
child.stderr.on('data', chunk => { stderr += chunk.toString(); });
const client = new Client({ name: 'airline-project-mcp-test', version: '1.0.0' });

try {
  let ready = false;
  for (let attempt = 0; attempt < 40; attempt++) {
    if (child.exitCode !== null) throw new Error('MCP server exited: ' + stderr);
    try {
      const response = await fetch(base + '/health');
      if (response.ok) { ready = true; break; }
    } catch {}
    await delay(100);
  }
  assert.ok(ready, 'MCP HTTP server starts: ' + stderr);

  await client.connect(new StreamableHTTPClientTransport(new URL(base + '/mcp')));
  const { tools } = await client.listTools();
  const names = new Set(tools.map(tool => tool.name));
  for (const name of [
    'project_map', 'search_project', 'list_files', 'search_file',
    'read_file', 'get_database_catalogue', 'inspect_database', 'search_database_context', 'search_business_dictionary', 'inspect_business_dictionary', 'query_database', 'cancel_workflow_run'
  ]) assert.ok(names.has(name), 'MCP server exposes ' + name);
  assert.ok(tools.find(tool => tool.name === 'query_database').description.includes('READ ONLY'));
  const cancelTool = tools.find(tool => tool.name === 'cancel_workflow_run');
  assert.ok(cancelTool.description.includes('explicitly asks'), 'workflow cancellation is owner-directed');
  assert.ok(cancelTool.inputSchema.properties.confirmation, 'workflow cancellation requires explicit confirmation');
  console.log('project MCP: HTTP protocol and read-only tools passed');
} finally {
  await client.close().catch(() => {});
  child.kill('SIGTERM');
}
