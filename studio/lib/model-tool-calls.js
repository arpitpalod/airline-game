/**
 * Normalise provider-emitted tool calls into the OpenAI-compatible shape used
 * by Studio's orchestration loop. Some DeepSeek-compatible routes return
 * DSML calls as assistant message content instead of populating tool_calls.
 */
function decodeAttribute(source, name) {
  const match = source.match(new RegExp('(?:^|\\s)' + name + '\\s*=\\s*(["\\'])(.*?)\\1', 'i'));
  return match ? match[2] : null;
}

function parseParameterValue(raw, isString) {
  const value = String(raw || '').trim();
  if (isString) return value;
  try { return JSON.parse(value); }
  catch { return value; }
}

export function normaliseModelToolCalls(message) {
  if (Array.isArray(message?.tool_calls) && message.tool_calls.length) {
    return { toolCalls: message.tool_calls, detected: false, error: null };
  }
  const source = String(message?.content || '');
  // DSML uses full-width vertical bars; some gateways also insert zero-width
  // characters between the angle bracket and token.
  const normalised = source.replace(/[\\u200B-\\u200D\\uFEFF]/g, '').replace(/｜/g, '|');
  const invokePattern = /<\\|DSML\\|\\s*invoke\\b([^>]*)>/gi;
  const starts = [];
  let match;
  while ((match = invokePattern.exec(normalised))) starts.push({ index: match.index, end: invokePattern.lastIndex, attributes: match[1] });
  if (!starts.length) return { toolCalls: [], detected: false, error: null };

  const toolCalls = [];
  for (let index = 0; index < starts.length; index++) {
    const current = starts[index];
    const end = starts[index + 1]?.index ?? normalised.length;
    const block = normalised.slice(current.end, end);
    const name = decodeAttribute(current.attributes, 'name');
    if (!name) return { toolCalls: [], detected: true, error: 'A DSML tool invocation did not include a tool name.' };

    const parameters = {};
    const parameterPattern = /<\\|DSML\\|\\s*parameter\\b([^>]*)>([\\s\\S]*?)<\\/\\|DSML\\|\\s*parameter\\s*>/gi;
    let parameter;
    let argumentsValue = null;
    while ((parameter = parameterPattern.exec(block))) {
      const parameterName = decodeAttribute(parameter[1], 'name');
      if (!parameterName) return { toolCalls: [], detected: true, error: 'A DSML tool parameter did not include a parameter name.' };
      const value = parseParameterValue(parameter[2], decodeAttribute(parameter[1], 'string') === 'true');
      if (parameterName === 'arguments') {
        if (typeof value === 'string') {
          try { argumentsValue = JSON.parse(value); }
          catch { return { toolCalls: [], detected: true, error: 'The DSML tool arguments were not valid JSON.' }; }
        } else argumentsValue = value;
      } else {
        parameters[parameterName] = value;
      }
    }

    const args = argumentsValue ?? parameters;
    if (!args || typeof args !== 'object' || Array.isArray(args)) {
      return { toolCalls: [], detected: true, error: 'The DSML tool arguments must resolve to a JSON object.' };
    }
    toolCalls.push({
      id: 'dsml_' + (index + 1),
      type: 'function',
      function: { name, arguments: JSON.stringify(args) }
    });
  }
  return { toolCalls, detected: true, error: null };
}
