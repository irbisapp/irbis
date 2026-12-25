export interface Shortcut { keys: string; label: string; command?: string; combo?: { key: string; shift?: boolean } }
/** One list drives the menu, the key handler, the palette and the help sheet. */
export const SHORTCUTS: Shortcut[] = [
  { keys: '⌘K', label: 'Point', command: 'point', combo: { key: 'k' } },
  { keys: '⌘R', label: 'Review', command: 'review', combo: { key: 'r' } },
  { keys: '⌘P', label: 'Command palette', command: 'palette', combo: { key: 'p' } },
  { keys: '⌘1 to ⌘9', label: 'Jump to a card' },
  { keys: '⌘T', label: 'New tab', command: 'new-tab', combo: { key: 't' } },
  { keys: '⌘D', label: 'Split right', command: 'split-right', combo: { key: 'd' } },
  { keys: '⌘⇧D', label: 'Split down', command: 'split-down', combo: { key: 'd', shift: true } },
  { keys: '⌘W', label: 'Close pane', command: 'close-pane', combo: { key: 'w' } },
  { keys: '⌘]', label: 'Next pane', command: 'next-pane', combo: { key: ']' } },
  { keys: '⌘⇧]', label: 'Next tab', command: 'next-tab', combo: { key: '}', shift: true } },
  { keys: '⌘⇧[', label: 'Previous tab', command: 'prev-tab', combo: { key: '{', shift: true } },
  { keys: '⌘F', label: 'Search the terminal', command: 'find', combo: { key: 'f' } },
  { keys: '⌘B', label: 'Toggle sidebar', command: 'toggle-sidebar', combo: { key: 'b' } },
  { keys: '⌘J', label: 'Toggle cards', command: 'toggle-cards', combo: { key: 'j' } },
  { keys: '⌘⇧P', label: 'Toggle preview', command: 'toggle-preview', combo: { key: 'p', shift: true } },
  { keys: '⌘O', label: 'Open a project', command: 'open-project', combo: { key: 'o' } },
  { keys: '⌘,', label: 'Settings', command: 'settings', combo: { key: ',' } },
  { keys: '⌘/', label: 'Show all shortcuts', command: 'shortcuts', combo: { key: '/' } }
]
export const POINT_KEYS: [string, string][] = [
  ['Arrows or Tab', 'Move between things you can point at'],
  ['Enter or click', 'Pick it'],
  ['⇧Enter or ⇧click', 'Add another item'],
  ['Type with nothing picked', 'Describe a command, Enter drafts it'],
  ['Esc', 'Leave']
]
export const SAY_KEYS: [string, string][] = [
  ['Enter', 'Start the agent'],
  ['⌘Enter', 'Split into independent tasks'],
  ['Tab', 'Next model'],
  ['⌘.', 'Compare with a second model'],
  ['⇧Tab', 'Next second model, while comparing'],
  ['↓', 'Next suggestion'],
  ['↑', 'Recent requests'],
  ['⇧Arrows, then ⇧Enter', 'Add more items']
]
export const REVIEW_KEYS: [string, string][] = [
  ['K', 'Keep'], ['T', 'Toss'], ['R', 'Redirect'], ['V', 'Try it'], ['← →', 'Move between results'], ['D', 'Side by side or inline'], ['Esc', 'Leave']
]
