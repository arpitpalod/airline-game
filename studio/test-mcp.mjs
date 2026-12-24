import assert from 'node:assert/strict';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js';

const client = new Client({ name: 'airline-project-mcp-test', version: '1.0.0' });
const transport = new StdioClientTransport({
  command: process.execPath,
  args: ['studio/scripts/project-mcp-server.js'],
  cwd: process.cwd()
});

try {
  await client.connect(transport);
  const { tools } = await client.listTools();
  const names = new Set(tools.map(tool => tool.name));
  for (const name of [
    'project_map', 'search_project', 'list_files', 'search_file',
    'read_file', 'get_database_catalogue', 'inspect_database', 'query_database'
  ]) assert.ok(names.has(name), 'MCP server exposes ' + name);
  assert.ok(tools.find(tool => tool.name === 'query_database').description.includes('READ ONLY'));
  console.log('project MCP: all read-only tools registered');
} finally {
  await client.close().catch(() => {});
}
