import { startProjectMcpStdio } from '../lib/project-mcp.js';

startProjectMcpStdio().catch(error => {
  // MCP stdio reserves stdout for protocol messages.
  console.error('Airline project MCP server failed:', error?.message || error);
  process.exitCode = 1;
});
