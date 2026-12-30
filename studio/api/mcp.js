import { timingSafeEqual } from 'node:crypto';
import { NodeStreamableHTTPServerTransport } from '@modelcontextprotocol/node';
import { createProjectMcpServer } from '../lib/project-mcp.js';

export const config = { maxDuration: 300 };

function authorised(req) {
  const match = /^Bearer\s+(.+)$/i.exec(req.headers.authorization || '');
  const supplied = match?.[1] || '';
  const expected = process.env.STUDIO_KEY || '';
  const suppliedBytes = Buffer.from(supplied);
  const expectedBytes = Buffer.from(expected);
  return expectedBytes.length > 0 && suppliedBytes.length === expectedBytes.length
    && timingSafeEqual(suppliedBytes, expectedBytes);
}

export default async function handler(req, res) {
  if (!authorised(req)) return res.status(401).json({ error: 'Unauthorised MCP client.' });
  if (req.method !== 'POST') return res.status(405).json({ error: 'MCP endpoint accepts POST requests only.' });

  const server = createProjectMcpServer();
  const transport = new NodeStreamableHTTPServerTransport({ sessionIdGenerator: undefined, enableJsonResponse: true });
  try {
    await server.connect(transport);
    await transport.handleRequest(req, res, req.body);
  } catch (error) {
    if (!res.headersSent) res.status(500).json({ error: 'MCP request failed.' });
    else res.end();
  } finally {
    try { await transport.close(); } catch {}
    try { await server.close(); } catch {}
  }
}
