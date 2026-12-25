import { contextBridge, ipcRenderer } from 'electron'
contextBridge.exposeInMainWorld('cue', {
  invoke: (method: string, args: unknown) => ipcRenderer.invoke('cue', method, args),
  on: (fn: (name: string, payload: unknown) => void) => { const h = (_: unknown, name: string, payload: unknown) => fn(name, payload); ipcRenderer.on('cue-event', h); return () => { ipcRenderer.off('cue-event', h) } }
})
