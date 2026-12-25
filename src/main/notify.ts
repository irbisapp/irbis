import type { NotifyType, Settings } from '../shared/types'

export interface Note { type: NotifyType; title: string; body: string; cardId?: string }
/** Several things at once become one notification. */
export function group(notes: Note[]): { title: string; body: string; cardId?: string } {
  if (notes.length === 1) return notes[0]!
  return { title: `${notes.length} updates from Cue`, body: notes.slice(0, 4).map(n => `${n.title}: ${n.body}`.slice(0, 90)).join('\n') + (notes.length > 4 ? `\nand ${notes.length - 4} more` : ''), cardId: (notes.find(n => n.type === 'needs_me' || n.type === 'stuck') ?? notes.find(n => n.cardId))?.cardId }
}
export class Notifier {
  private waiting: Note[] = []; private timer?: NodeJS.Timeout
  constructor(private o: { settings: () => Settings; focused: () => boolean; show: (n: { title: string; body: string; cardId?: string }) => void; delay?: number }) {}
  add(n: Note) {
    const s = this.o.settings(); if (!s.notifications || s.notify[n.type] === false || this.o.focused()) return
    this.waiting.push(n)
    this.timer ??= setTimeout(() => { this.timer = undefined; const w = this.waiting; this.waiting = []; if (!this.o.focused()) this.o.show(group(w)) }, this.o.delay ?? 1200)
  }
}
