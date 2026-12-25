import type { Maker } from './types'

/** The company behind a model, worked out from its id. The tool running it does not matter. */
export function makerOf(model: string): Maker {
  const id = model.toLowerCase()
  const last = id.split('/').pop() ?? id
  if (/deepseek/.test(id)) return 'deepseek'
  if (/minimax|abab/.test(id)) return 'minimax'
  if (/claude/.test(last)) return 'claude'
  if (/gemini/.test(last)) return 'gemini'
  if (/^(gpt|chatgpt|codex|o[1-9](-|$))/.test(last)) return 'openai'
  return 'other'
}
export const MAKER_NAME: Record<Maker, string> = {
  claude: 'Claude', openai: 'OpenAI', gemini: 'Gemini', deepseek: 'DeepSeek', minimax: 'MiniMax', other: 'Other'
}
