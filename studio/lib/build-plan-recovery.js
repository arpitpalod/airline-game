// Successful plan validation is an intermediate checkpoint, not a user-facing completion.
// MCP tools return their structured payload inside a text content block.
export function isSuccessfulBuildPlanValidation(result) {
  if (!result || result.isError === true || !Array.isArray(result.content)) return false;
  const part = result.content.find(item => item?.type === 'text' && typeof item.text === 'string');
  if (!part) return false;
  try { return JSON.parse(part.text)?.valid === true; }
  catch { return false; }
}
