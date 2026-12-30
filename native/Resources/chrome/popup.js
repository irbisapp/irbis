const at = id => document.getElementById(id), show = (title, text, go, code) => { at('title').textContent = title; at('text').textContent = text; at('go').textContent = go || ''; at('form').hidden = !go; at('code').hidden = !code; if (go) (code ? at('code') : at('go')).focus() };
(async () => {
  const { why, tab, url } = await chrome.storage.session.get(['why', 'tab', 'url']), again = async () => { await chrome.runtime.sendMessage({ start: tab }); close() };
  if (why === 'site') { const o = new URL(url).origin; show('Point here too?', `${o} is not on this Mac. What you point at there goes to Irbis and to the agent you start.`, 'Allow this site'); at('form').onsubmit = async e => { e.preventDefault(); const { sites = [] } = await chrome.storage.local.get('sites'); await chrome.storage.local.set({ sites: [...new Set([...sites, o])] }); again() } }
  else if (why === 'page') show('Not on this page', 'Chrome does not let extensions work here. Open a page you are building, such as localhost:3000.');
  else if (why === 'closed') { show('Irbis is not open', 'Open Irbis and a project, then try again.', 'Try again'); at('form').onsubmit = e => { e.preventDefault(); again() } }
  else {
    show('Connect to Irbis', why === 'missing' ? 'Chrome cannot find Irbis. In Irbis, open Settings, Browser, and press Set up.' : 'In Irbis, open Settings, Browser, and press Set up. Then type the code it shows.', 'Connect', true);
    at('form').onsubmit = async e => { e.preventDefault(); at('bad').textContent = ''; at('go').disabled = true; const a = await chrome.runtime.sendMessage({ pair: at('code').value }); at('go').disabled = false; if (a.ok) show('Connected', 'Open a page you are building and press the Irbis button or ⇧⌘K.'); else { at('bad').textContent = a.why === 'missing' ? 'Chrome cannot find Irbis. Press Set up in Irbis first.' : a.text; at('code').select() } }
  }
})();
