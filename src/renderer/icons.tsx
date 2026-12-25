import type { ReactNode } from 'react'
import type { Maker, ModelInfo, TaskKind } from '../shared/types'
import claude from './logos/claude.svg'
import openai from './logos/openai.svg'
import gemini from './logos/gemini.svg'
import deepseek from './logos/deepseek.png'
import minimax from './logos/minimax.svg'

const LOGOS: Partial<Record<Maker, string>> = { claude, openai, gemini, deepseek, minimax }
const P: Record<string, ReactNode> = {
  fix: <path d="M10.5 2.5a3 3 0 0 0-3.8 3.8L2.5 10.500a1.800 1.800 0 0 0 2.500 2.500L9.200 8.800A3 3 0 0 0 13 5l-1.900 1.900-2-2z" />,
  build: <path d="M8 3v10M3 8h10" />, test: <path d="M3 8.500l3.500 3.500L13 4.500" />,
  explain: <><circle cx="8" cy="8" r="5.500" /><path d="M6.500 6.500a1.500 1.500 0 1 1 2 1.500c-.4.200-.5.500-.5 1M8 11v.1" /></>,
  chevron: <path d="M6 4l4 4-4 4" />, down: <path d="M4 6l4 4 4-4" />, close: <path d="M4 4l8 8M12 4l-8 8" />, plus: <path d="M8 3v10M3 8h10" />,
  file: <path d="M4 2.500h5l3 3v8H4zM9 2.500v3h3" />, right: <><rect x="2.500" y="3" width="11" height="10" rx="1.500" /><path d="M8 3v10" /></>, below: <><rect x="2.500" y="3" width="11" height="10" rx="1.500" /><path d="M2.500 8h11" /></>,
  neutral: <><rect x="3" y="3" width="10" height="10" rx="2.500" /><circle cx="8" cy="8" r="1.500" /></>
}
export const Icon = ({ name, size = 14 }: { name: string; size?: number }) => <svg width={size} height={size} viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.3" strokeLinecap="round" strokeLinejoin="round" aria-hidden style={{ flex: 'none' }}>{P[name]}</svg>
export const KIND_LABEL: Record<TaskKind, string> = { fix: 'Fix', build: 'Build', test: 'Test', explain: 'Explain' }
export const Logo = ({ maker, size = 16 }: { maker: Maker; size?: number }) => <span className={`logo ${maker}`} data-logo={maker} style={{ width: size, height: size }}>{LOGOS[maker] ? <img src={LOGOS[maker]} alt="" draggable={false} /> : <Icon name="neutral" size={size} />}</span>
export const Model = ({ model, size }: { model: ModelInfo; size?: number }) => <span className="row" style={{ gap: 6 }}><Logo maker={model.maker} size={size} /><span className="cut">{model.name}</span>{model.via && <span className="dim" style={{ fontSize: 11 }}>via {model.via}</span>}</span>
