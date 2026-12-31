/**
 * Convert supported provider tool-call envelopes and serialisations into the
 * OpenAI Chat Completions tool-call shape consumed by Studio's single,
 * validated orchestration path.
 *
 * Supported representations:
 * - OpenAI-compatible message.tool_calls and legacy function_call
 * - Anthropic Messages content blocks (tool_use)
 * - Gemini functionCall parts / candidates
 * - Common Cohere-style and camelCase tool-call objects
 * - DeepSeek DSML, Qwen <tool_call>, and explicit <|tool_call|> JSON blocks
 *
 * This is deliberately an adapter, not a permissive "guess what the model
 * meant" parser. Unknown/malformed structured calls fail closed.
 */
function plainObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function parseArguments(value, label = 'tool arguments') {
  if (typeof value === 'string') {
    try { value = JSON.parse(value); }
    catch { throw new Error('The ' + label + ' were not valid JSON.'); }
  }
  if (!plainObject(value)) throw new Error('The ' + label + ' must resolve to a JSON object.');
  return value;
}

function makeCall(name, args, id, index) {
  if (typeof name !== 'string' || !name.trim()) throw new Error('A structured tool call did not include a tool name.');
  return {
    id: typeof id === 'string' && id ? id : 'provider_tool_' + (index + 1),
    type: 'function',
    function: { name: name.trim(), arguments: JSON.stringify(parseArguments(args)) }
  };
}

function normaliseCallArray(calls, sourceName) {
  if (!Array.isArray(calls)) throw new Error(sourceName + ' must be an array.');
  return calls.map((call, index) => {
    if (!plainObject(call)) throw new Error(sourceName + ' contains an invalid tool call.');
    const fn = plainObject(call.function) ? call.function : {};
    const name = fn.name ?? call.name ?? call.tool_name;
    const args = fn.arguments ?? call.arguments ?? call.input ?? call.parameters ?? call.args;
    if (call.type === 'function' && typeof fn.name === 'string' && typeof fn.arguments === 'string') {
      parseArguments(fn.arguments);
      return call;
    }
    return makeCall(name, args ?? {}, call.id ?? call.tool_call_id, index);
  });
}

function decodeAttribute(source, name) {
  const match = source.match(new RegExp('(?:^|\\s)' + name + '\\s*=\\s*["\\x27]([^"\\x27]*)["\\x27]', 'i'));
  return match ? match[1] : null;
}

function parseDsml(source) {
  const normalised = source.replace(/[\u200B-\u200D\uFEFF]/g, '').replace(/｜/g, '|');
  const invokePattern = /<\|DSML\|\s*invoke\b([^>]*)>/gi;
  const starts = [];
  let match;
  while ((match = invokePattern.exec(normalised))) starts.push({ index: match.index, end: invokePattern.lastIndex, attributes: match[1] });
  if (!starts.length) return null;

  const calls = [];
  for (let index = 0; index < starts.length; index++) {
    const current = starts[index];
    const end = starts[index + 1]?.index ?? normalised.length;
    const block = normalised.slice(current.end, end);
    const name = decodeAttribute(current.attributes, 'name');
    if (!name) throw new Error('A DSML tool invocation did not include a tool name.');
    const parameters = {};
    const parameterPattern = /<\|DSML\|\s*parameter\b([^>]*)>([\s\S]*?)<\/\|DSML\|\s*parameter\s*>/gi;
    let parameter;
    let argumentsValue;
    while ((parameter = parameterPattern.exec(block))) {
      const parameterName = decodeAttribute(parameter[1], 'name');
      if (!parameterName) throw new Error('A DSML tool parameter did not include a parameter name.');
      const raw = parameter[2].trim();
      const value = decodeAttribute(parameter[1], 'string') === 'true' ? raw : (() => {
        try { return JSON.parse(raw); } catch { return raw; }
      })();
      if (parameterName === 'arguments') {
        argumentsValue = typeof value === 'string' ? parseArguments(value, 'DSML tool arguments') : value;
      } else parameters[parameterName] = value;
    }
    calls.push(makeCall(name, argumentsValue ?? parameters, null, index));
  }
  return calls;
}

function parseTaggedJson(source) {
  const patterns = [
    /<tool_call>\s*([\s\S]*?)\s*<\/tool_call>/gi,
    /<\|tool_call\|>\s*([\s\S]*?)(?=<\|tool_call\|>|$)/gi
  ];
  const calls = [];
  for (const pattern of patterns) {
    let match;
    while ((match = pattern.exec(source))) {
      let payload;
      try { payload = JSON.parse(match[1].trim()); }
      catch { throw new Error('A tagged tool-call payload was not valid JSON.'); }
      if (Array.isArray(payload)) calls.push(...normaliseCallArray(payload, 'Tagged tool calls'));
      else calls.push(makeCall(payload.name ?? payload.tool ?? payload.function?.name,
        payload.arguments ?? payload.input ?? payload.parameters ?? payload.function?.arguments ?? {},
        payload.id, calls.length));
    }
    if (calls.length) return calls;
  }
  return null;
}


function parseOtherTaggedFormats(source) {
  // DeepSeek's token-delimited format: tool separator, tool name, JSON args.
  const deepSeek = source.replace(/▁/g, '_');
  const deepSeekBlock = deepSeek.match(/<\|tool_calls_begin\|>([\s\S]*?)<\|tool_calls_end\|>/i);
  if (deepSeekBlock) {
    const segments = deepSeekBlock[1].split(/<\|tool_sep\|>/i).filter(Boolean);
    return segments.map((segment, index) => {
      const split = segment.match(/^\s*([^\s<]+)\s*<\|tool_args_begin\|>([\s\S]*)$/i);
      if (!split) throw new Error('A DeepSeek token-delimited tool call was incomplete.');
      let args;
      try { args = JSON.parse(split[2].trim()); }
      catch { throw new Error('A DeepSeek token-delimited tool-call payload was not valid JSON.'); }
      return makeCall(split[1], args, null, index);
    });
  }

  // Mistral serialises one or more calls after [TOOL_CALLS].
  const mistral = source.match(/\[TOOL_CALLS\]\s*([\s\S]*?)\s*$/i);
  if (mistral) {
    let payload;
    try { payload = JSON.parse(mistral[1].trim()); }
    catch { throw new Error('The Mistral TOOL_CALLS payload was not valid JSON.'); }
    return normaliseCallArray(Array.isArray(payload) ? payload : [payload], 'Mistral TOOL_CALLS');
  }

  // Hermes-style assistant-to-tool messages embedded in a text completion.
  const hermesPattern = /<\|im_start\|>assistant\s+to=([^\s<]+)[^\n<]*?(?:<\|json\|>)?([\s\S]*?)<\|im_end\|>/gi;
  const hermesCalls = [];
  let match;
  while ((match = hermesPattern.exec(source))) {
    let args;
    try { args = JSON.parse(match[2].trim()); }
    catch { throw new Error('A Hermes-style tool-call payload was not valid JSON.'); }
    hermesCalls.push(makeCall(match[1], args, null, hermesCalls.length));
  }
  return hermesCalls.length ? hermesCalls : null;
}

function callsFromBlocks(blocks) {
  if (!Array.isArray(blocks)) return null;
  const calls = blocks.filter(block => plainObject(block) &&
    ['tool_use', 'function_call', 'functionCall'].includes(block.type));
  if (!calls.length) return null;
  return calls.map((block, index) => makeCall(
    block.name ?? block.function?.name,
    block.input ?? block.arguments ?? block.args ?? block.function?.arguments ?? {},
    block.id ?? block.call_id,
    index
  ));
}

export function normaliseModelToolCalls(message, response = null) {
  try {
    if (Array.isArray(message?.tool_calls) && message.tool_calls.length) {
      return { toolCalls: normaliseCallArray(message.tool_calls, 'message.tool_calls'), detected: true, error: null };
    }
    if (Array.isArray(message?.toolCalls) && message.toolCalls.length) {
      return { toolCalls: normaliseCallArray(message.toolCalls, 'message.toolCalls'), detected: true, error: null };
    }
    if (plainObject(message?.function_call)) {
      const fn = message.function_call;
      return { toolCalls: [makeCall(fn.name, fn.arguments ?? fn.parameters ?? {}, fn.id, 0)], detected: true, error: null };
    }

    const blocks = callsFromBlocks(message?.content)
      || callsFromBlocks(message?.parts)
      || callsFromBlocks(response?.content);
    if (blocks) return { toolCalls: blocks, detected: true, error: null };

    if (Array.isArray(response?.output)) {
      const outputCalls = response.output.filter(item => item?.type === 'function_call');
      if (outputCalls.length) {
        return { toolCalls: outputCalls.map((item, index) =>
          makeCall(item.name, item.arguments ?? item.input ?? {}, item.call_id ?? item.id, index)
        ), detected: true, error: null };
      }
    }

    const candidates = response?.candidates;
    if (Array.isArray(candidates)) {
      const geminiCalls = [];
      for (const candidate of candidates) {
        for (const part of candidate?.content?.parts || []) {
          if (plainObject(part?.functionCall)) {
            const fn = part.functionCall;
            geminiCalls.push(makeCall(fn.name, fn.args ?? fn.arguments ?? {}, fn.id, geminiCalls.length));
          }
        }
      }
      if (geminiCalls.length) return { toolCalls: geminiCalls, detected: true, error: null };
    }

    const source = typeof message?.content === 'string' ? message.content
      : typeof response?.output_text === 'string' ? response.output_text : '';
    if (!source) return { toolCalls: [], detected: false, error: null };

    const cleaned = source.replace(/[\u200B-\u200D\uFEFF]/g, '').replace(/｜/g, '|');
    const dsml = parseDsml(cleaned);
    if (dsml) return { toolCalls: dsml, detected: true, error: null };
    const tagged = parseTaggedJson(cleaned);
    if (tagged) return { toolCalls: tagged, detected: true, error: null };
    const otherTagged = parseOtherTaggedFormats(cleaned);
    if (otherTagged) return { toolCalls: otherTagged, detected: true, error: null };
    return { toolCalls: [], detected: false, error: null };
  } catch (error) {
    return { toolCalls: [], detected: true, error: String(error?.message || error) };
  }
}
