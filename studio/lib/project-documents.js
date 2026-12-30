export const DOCUMENTS = [
  { id: 'overview', title: 'Project overview', path: 'README.md', group: 'Start here', description: 'What the airline game is, where its rules live and how the Studio fits in.', status: 'Project overview', tone: 'neutral' },
  { id: 'spec', title: 'Game specification', path: 'docs/SPEC.md', group: 'Game design', description: 'The authoritative game rules, locked decisions, architecture, open items and roadmap.', status: 'Source of truth', tone: 'good' },
  { id: 'plan', title: 'Project plan', path: 'docs/PLAN.md', group: 'Decisions & plans', description: 'Working rules, proposed order of work, risks and items that still need the owner’s word.', status: 'Proposal · not fully agreed', tone: 'warning' },
  { id: 'markets', title: 'Moving markets strategy', path: 'docs/MOVING-MARKETS.md', group: 'Decisions & plans', description: 'The agreed direction for markets that evolve over time; detailed choices remain open.', status: 'Direction agreed · details open', tone: 'warning' },
  { id: 'memory', title: 'Project memory design', path: 'docs/PROJECT-MEMORY.md', group: 'Architecture', description: 'How decisions, provenance, approval, versioning and retrieval are intended to work.', status: 'Design approved · phased delivery', tone: 'good' },
  { id: 'engineering-standards', title: 'Engineering standards', path: 'docs/ENGINEERING-STANDARDS.md', group: 'Engineering', description: 'Canonical engineering standards, scope discipline, verification requirements and defect-investigation rules.', status: 'Canonical policy', tone: 'good' },
  { id: 'build-notes', title: 'Build notes & decisions', path: 'CLAUDE.md', group: 'Engineering', description: 'Implementation history, live-state notes, build constraints and engineering rules.', status: 'Engineering reference', tone: 'neutral' }
];
const REPO = 'arpitpalod/airline-game', TTL = 5 * 60 * 1000, cache = new Map();

export function sectionId(title, line) {
  const slug = String(title).toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 64) || 'section';
  return 'section-' + line + '-' + slug;
}

export function parseHeadings(markdown) {
  const rows = [], stack = [], lines = String(markdown || '').split(/\r?\n/);
  let inFence = false;
  for (let i = 0; i < lines.length; i++) {
    if (/^\s*(?:\x60{3}|~~~)/.test(lines[i])) { inFence = !inFence; continue; }
    if (inFence) continue;
    const match = /^(#{1,6})\s+(.+?)\s*#*\s*$/.exec(lines[i]);
    if (!match) continue;
    const level = match[1].length, title = match[2].trim();
    while (stack.length && stack[stack.length - 1].level >= level) stack.pop();
    const parent = stack.length ? stack[stack.length - 1] : null;
    const row = { id: sectionId(title, i + 1), title, level, line: i + 1, parent: parent?.id || null, path: [...(parent?.path || []), title] };
    rows.push(row); stack.push(row);
  }
  return rows;
}

async function fetchDocument(doc) {
  const cached = cache.get(doc.id);
  if (cached && Date.now() - cached.at < TTL) return cached.value;
  const url = 'https://raw.githubusercontent.com/' + REPO + '/main/' + doc.path;
  const response = await fetch(url, { headers: { Accept: 'text/plain' } });
  if (!response.ok) throw new Error('Could not load ' + doc.path + ' from GitHub (HTTP ' + response.status + ').');
  const content = await response.text();
  const value = { document: doc, content, source_url: 'https://github.com/' + REPO + '/blob/main/' + doc.path, fetched_at: new Date().toISOString(), headings: parseHeadings(content) };
  cache.set(doc.id, { at: Date.now(), value });
  return value;
}

export async function getProjectDocument(id) {
  const doc = DOCUMENTS.find(item => item.id === id);
  if (!doc) throw new Error('Unknown project document.');
  return fetchDocument(doc);
}

export async function searchProjectDocuments(query, maxResults = 48) {
  const q = String(query || '').trim().toLowerCase();
  if (q.length < 2) return { query: q, results: [] };
  const terms = [...new Set(q.split(/\s+/).map(x => x.replace(/[^\p{L}\p{N}_-]/gu, '')).filter(x => x.length > 1))];
  if (!terms.length) return { query: q, results: [] };
  const docs = await Promise.all(DOCUMENTS.map(async doc => {
    try { return await fetchDocument(doc); } catch { return null; }
  }));
  const results = [];
  for (const item of docs.filter(Boolean)) {
    const lines = item.content.split(/\r?\n/), headings = item.headings, candidates = [];
    let current = null, headingIndex = 0;
    for (let i = 0; i < lines.length; i++) {
      while (headingIndex < headings.length && headings[headingIndex].line === i + 1) current = headings[headingIndex++];
      const line = lines[i], lower = line.toLowerCase(), hits = terms.filter(term => lower.includes(term));
      if (!hits.length) continue;
      const all = hits.length === terms.length;
      const score = hits.length * 3 + (all ? 8 : 0) + (lower.includes(q) ? 12 : 0);
      candidates.push({
        document_id: item.document.id, document_title: item.document.title, path: item.document.path,
        source_url: item.source_url + '#L' + (i + 1), section: current?.title || 'Introduction',
        section_id: current?.id || null, section_path: current?.path || [], line: i + 1,
        snippet: line.trim().replace(/\s+/g, ' ').slice(0, 260), score,
        status: item.document.status, tone: item.document.tone
      });
    }
    candidates.sort((a, b) => b.score - a.score || a.line - b.line);
    results.push(...candidates.slice(0, 8));
  }
  results.sort((a, b) => b.score - a.score || a.document_title.localeCompare(b.document_title));
  return { query: q, results: results.slice(0, maxResults) };
}

export function listProjectDocuments() {
  return DOCUMENTS.map(({ id, title, path, group, description, status, tone }) => ({
    id, title, path, group, description, status, tone,
    source_url: 'https://github.com/' + REPO + '/blob/main/' + path
  }));
}
