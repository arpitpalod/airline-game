import { writeFile } from 'node:fs/promises';
import { searchProject } from '../lib/knowledge.js';
const query = [process.env.CARD_TITLE, process.env.CARD_BODY].filter(Boolean).join('\n').slice(0, 6000);
if (!query.trim()) throw new Error('Build card title and description are required.');
const relevant = JSON.parse(await searchProject(query, { max_chars: 12000 }));
const context = { version: 2, generated_at: new Date().toISOString(), task: query, relevant_project_and_database_context: relevant,
  instructions: 'Compact task-specific discovery aid, not an authoritative source. Read canonical source files and relevant sections of docs/ENGINEERING-STANDARDS.md, docs/BUILD-GOVERNANCE.md and docs/SPEC.md as needed. Do not repeat broad repository discovery; retrieve additional files or schema details on demand.',
  security: 'No database rows, database credentials, API keys or secrets are included.' };
const serialised = JSON.stringify(context);
await writeFile(process.env.PROJECT_CONTEXT_FILE, serialised, { mode: 0o600 });
console.log('Prepared compact task context (' + Buffer.byteLength(serialised) + ' bytes).');