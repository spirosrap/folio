// Runs in Folio's page before its own scripts. It changes nothing in the page: it only
// tells the Mac app what the window around the page needs to know.
(() => {
  const tell = (name, body) => { try { webkit.messageHandlers.folio.postMessage({ name, ...body }); } catch {} };
  const root = document.documentElement;

  // What goes wrong in the page, for the app's log.
  addEventListener('error', e => {
    if (/^ResizeObserver loop/.test(e.message || '')) return;   // a notice that a layout took a second pass, not a fault
    tell('error', { text: String(e.message || e), at: `${(e.filename || '').split('/').pop()}:${e.lineno || 0}` });
  });
  addEventListener('unhandledrejection', e => { const r = e.reason; tell('error', { text: 'Unhandled: ' + String(r && (r.stack || r.message) || r) }); });

  // The page's colours, so the window's frame matches it. `chosen` is empty while the page follows the system.
  const look = () => {
    let chosen = ''; try { chosen = localStorage.getItem('folio-theme') || ''; } catch {}
    const clear = c => !c || /^(transparent|rgba\(0, 0, 0, 0\))$/.test(c);
    const body = document.body ? getComputedStyle(document.body).backgroundColor : '';
    const paper = clear(body) ? getComputedStyle(root).backgroundColor : body;
    tell('look', { theme: root.dataset.theme || '', chosen: chosen === 'light' || chosen === 'dark' ? chosen : '', paper: clear(paper) ? '' : paper });
  };

  // The page's own list of pages, for the Go menu, and which one is open.
  const pages = () => tell('pages', {
    list: [...document.querySelectorAll('#views button[data-view]')].map(b => ({ view: b.dataset.view, name: b.textContent.trim(), hint: b.title || '' })),
    open: root.dataset.view || '',
  });

  new MutationObserver(list => {
    if (list.some(m => m.attributeName === 'data-view')) tell('view', { open: root.dataset.view || '' });
    if (list.some(m => m.attributeName !== 'data-view')) look();
  }).observe(root, { attributes: true, attributeFilter: ['data-theme', 'data-accent', 'data-view'] });

  // The wall display fills the screen: the app keeps the screen awake meanwhile.
  document.addEventListener('fullscreenchange', () => tell('wall', { on: !!document.fullscreenElement }));

  document.addEventListener('DOMContentLoaded', () => { look(); pages(); tell('ready', {}); });
})();
