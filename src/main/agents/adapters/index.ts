import type { AdapterId } from '../../../shared/types'
import { claude } from './claude'
import { fake } from './fake'
import type { AgentAdapter } from './types'
export const adapters: AgentAdapter[] = process.env.CUE_FAKE_AGENT
  ? [fake, ...(process.env.CUE_REAL_AGENTS ? [claude] : [])]
  : [claude]
export const adapter = (id: AdapterId) => adapters.find(a => a.id === id)
