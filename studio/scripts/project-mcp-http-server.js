import { createServer } from 'node:http';
import { NodeStreamableHTTPServerTransport } from '@modelcontextprotocol/node';
import { createProjectMcpServer } from '../lib/project-mcp.js';

const port = Number(process.env.PROJECT_MCP_PORT || 8765);
const http = createServer(async (req, res) => {
  if (req.method === 'GET' && req.url === '/health') {
    res.writeHead(200, { 'content-type': 'text/plain' });
    return res.end('ok');
  }
  if (req.method !== 'POST' || req.url !== '/mcp') {
    res.writeHead(404, { 'content-type': 'application/json' });
    return res.end(JSON.stringify({ error: 'Not found' }));
  }

  const server = createProjectMcpServer();
  const transport = new NodeStreamableHTTPServerTransport({
    sessionIdGenerator: undefined,
    enableJsonResponse: true
  });
  try {
    await server.connect(transport);
    await transport.handleRequest(req, res);
  } catch (error) {
    if (!res.headersSent) {
      res.writeHead(500, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ error: 'Project MCP request failed.' }));
    } else res.end();
  } finally {
    try { await transport.close(); } catch {}
    try { await server.close(); } catch {}
  }
});

http.listen(port, '127.0.0.1', () => {
  console.error('Airline Project MCP listening on 127.0.0.1:' + port);
});
