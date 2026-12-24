import { randomUUID } from 'node:crypto';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
export const validConversationId = value => typeof value === 'string' && UUID.test(value);
export function makeTitle(value) {
  const title = String(value || '').replace(/\s+/g, ' ').trim().slice(0, 80);
  return title || 'New chat';
}
export function normaliseMessages(input) {
  if (!Array.isArray(input) || input.length < 1 || input.length > 50) throw new Error('Send between 1 and 50 messages at a time.');
  return input.map(m => {
    if (!m || !['user', 'assistant'].includes(m.role) || typeof m.content !== 'string' || !m.content.trim() || m.content.length > 50000)
      throw new Error('A message is invalid or too long.');
    const id = m.id && UUID.test(m.id) ? m.id : randomUUID();
    const cost = Number(m.cost || 0);
    if (!Number.isFinite(cost) || cost < 0 || cost > 1000) throw new Error('Invalid message cost.');
    return {
      id, role: m.role, content: m.content, model: typeof m.model === 'string' ? m.model.slice(0, 200) : null,
      cost
    };
  });
}
