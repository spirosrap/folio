// Runs in Folio's page before its own scripts. It tells the Mac app what the window around the page
// needs to know, and leaves the page as it is, with one nudge (the tabs, at the end).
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

  document.addEventListener('DOMContentLoaded', () => {
    look(); pages(); tell('ready', {});
    // The one nudge. The header's tabs fold under "More" when they do not fit, and the page checks that again
    // when the header changes size. It does not when the tabs lose room to what sits beside them (the market's
    // status arrives after the page does), which at a common window size leaves the last tabs cut off.
    const nav = document.getElementById('views');
    if (nav && typeof fitTabs === 'function') new ResizeObserver(() => requestAnimationFrame(() => fitTabs())).observe(nav);
  });
})();
