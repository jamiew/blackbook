/* Blackbook's player chrome. Rendering and transport belong to canvasplayer. */
const base = document.querySelector('meta[name="canvasplayer"]').content;
const [{ isLandscape }, { GmlPlayer, EFFECTS, LAYERS }, { transport, switches, secs }] = await Promise.all([
  import(`${base}/gml.js`), import(`${base}/gml-player.js`), import(`${base}/gml-ui.js`)
]);
const STORE_KEY = 'blackbook.player.v2';
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;
const LOOKS = {
  Marker: { renderer: 'canvas', mode: 'marker', effects: ['ghost', 'smooth'], layers: ['ink', 'drips'] },
  Technical: { renderer: 'canvas', mode: 'hairline', effects: [], layers: ['ink', 'points', 'vectors', 'bounds', 'graph'] },
  '3D': { renderer: 'webgl', effects: ['dust', 'auto-rotate'], layers: [] },
  Wild: { renderer: 'canvas', mode: 'chisel', effects: ['ghost', 'smooth', 'bleed', 'jitter'], layers: ['ink', 'drips'] }
};
let webglModules;
function el(name, className, text) {
  const node = document.createElement(name);
  if (className) node.className = className;
  if (text != null) node.textContent = text;
  return node;
}
function button(text, onClick) {
  const node = el('button', null, text);
  node.type = 'button';
  node.addEventListener('click', onClick);
  return node;
}
function stored(key) {
  try { return localStorage.getItem(key); } catch { return null; }
}
function store(key, value) {
  try { localStorage.setItem(key, value); } catch { /* Private browsing may block storage. */ }
}
function remembered() {
  try { return JSON.parse(stored(STORE_KEY)); } catch { return null; }
}
function apply(player, look) {
  if (look.mode && player.setMode) player.setMode(look.mode);
  (player.capabilities?.effects || EFFECTS).forEach(name => player.setEffect(name, (look.effects || []).includes(name)));
  (player.capabilities?.layers || LAYERS).forEach(name => player.setLayer(name, (look.layers || []).includes(name)));
}
function currentLook(player, renderer) {
  return {
    renderer, mode: player.mode,
    effects: (player.capabilities?.effects || EFFECTS).filter(name => player.effects[name]),
    layers: (player.capabilities?.layers || LAYERS).filter(name => player.layers[name])
  };
}
const sameLook = (a, b) => a.renderer === b.renderer && a.mode === b.mode &&
  [...a.effects].sort().join() === [...b.effects].sort().join() &&
  [...a.layers].sort().join() === [...b.layers].sort().join();
function present(root, tag) {
  const meta = root.querySelector('[data-player-meta]');
  if (!meta) return;
  const count = tag.strokes.length;
  meta.textContent = [`${count} ${count === 1 ? 'stroke' : 'strokes'}`, `${tag.pointCount} pts`,
    `${secs(tag.duration)}s`, tag.rotate ? 'rot 90°' : null].filter(Boolean).join('  //  ');
}
function mount(root) {
  const payload = root.querySelector('script[type="application/json"]');
  let canvas = root.querySelector('.player__canvas');
  const stage = root.querySelector('.player__stage');
  if (!payload || !canvas || !stage) return;
  let data;
  try { data = JSON.parse(payload.textContent); }
  catch { root.dataset.error = 'Could not parse tag data'; return; }
  if (!data.strokes?.length) { root.dataset.error = 'No stroke data in this tag'; return; }
  const orient = tag => { tag.rotate = isLandscape({ up: tag.up }, tag.strokes); return tag; };
  let player = new GmlPlayer(canvas, orient(data));
  let renderer = 'canvas';
  let rendererChange = 0;
  root.player = player;
  root.dataset.renderer = renderer;
  const bar = root.querySelector('[data-player-controls]');
  let disposeTransport = transport(player, bar);
  let disposeSwitches;
  const status = el('p', 'player__status');
  status.setAttribute('role', 'status');
  stage.append(status);
  const pane = el('div', 'player__pane');
  pane.id = `player-settings-${data.id}`;
  pane.hidden = true;
  pane.setAttribute('role', 'region');
  pane.setAttribute('aria-label', 'Player settings');
  stage.append(pane);
  const toggle = button('', () => { showPane(pane.hidden); save(); });
  toggle.className = 'player__settings';
  toggle.innerHTML = '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.5" aria-hidden="true"><path d="m9 3-1 3-3 1-2 3 2 2-1 3 3 2 3-1 2 2 3-1 1-3 3-1 1-3-2-2 1-3-3-2-3 1-2-2Z"/><circle cx="11" cy="10.5" r="3"/></svg>';
  toggle.title = 'Player settings';
  toggle.setAttribute('aria-label', 'Player settings');
  toggle.setAttribute('aria-expanded', 'false');
  toggle.setAttribute('aria-controls', pane.id);
  stage.append(toggle);
  function showPane(on) {
    pane.hidden = !on;
    toggle.setAttribute('aria-expanded', String(on));
  }
  function save() { store(STORE_KEY, JSON.stringify({ ...currentLook(player, renderer), pane: !pane.hidden })); }
  const looks = el('div', 'player__looks');
  looks.setAttribute('role', 'group');
  looks.setAttribute('aria-label', 'Drawing style');
  Object.keys(LOOKS).forEach(name => {
    const chip = button(name, () => chooseLook(LOOKS[name]));
    chip.dataset.look = name;
    looks.append(chip);
  });
  stage.append(looks);
  function updateLooks() {
    const now = currentLook(player, renderer);
    looks.querySelectorAll('button').forEach(chip => chip.setAttribute('aria-pressed', String(sameLook(LOOKS[chip.dataset.look], now))));
  }
  function buildSettings() {
    disposeSwitches?.();
    pane.replaceChildren(el('strong', 'player__pane-title', 'Player settings'));
    disposeSwitches = switches(player, pane);
    updateLooks();
  }
  const onConfig = () => { updateLooks(); save(); };
  player.on('config', onConfig);
  async function chooseLook(look) {
    const change = ++rendererChange;
    const target = look.renderer || 'canvas';
    status.textContent = '';
    if (target !== renderer) {
      let ThreePlayer, THREE;
      if (target === 'webgl') {
        status.textContent = 'Loading 3D…';
        try {
          webglModules ||= Promise.all([import(`${base}/gml-three.js`), import(`${base}/three.module.min.js`)]);
          [{ ThreePlayer }, THREE] = await webglModules;
        } catch {
          webglModules = null;
          if (change === rendererChange) status.textContent = '3D could not load. Try again or choose another style.';
          return;
        }
      }
      if (change !== rendererChange) return;
      const fresh = canvas.cloneNode(false);
      const fraction = player.duration ? player.time / player.duration : 0;
      const playing = player.playing;
      canvas.replaceWith(fresh);
      let next;
      try { next = target === 'webgl' ? new ThreePlayer(THREE, fresh, data) : new GmlPlayer(fresh, data); }
      catch {
        fresh.replaceWith(canvas);
        status.textContent = '3D is unavailable on this device. The current drawing is still available.';
        return;
      }
      next.setSpeed(player.opts.speed);
      disposeTransport();
      disposeSwitches?.();
      player.off('config', onConfig);
      player.destroy();
      canvas = fresh;
      player = next;
      renderer = target;
      root.player = player;
      root.dataset.renderer = renderer;
      disposeTransport = transport(player, bar);
      player.seek(reduceMotion ? player.duration : fraction * player.duration);
      if (playing && !reduceMotion) player.play();
      player.on('config', onConfig);
    }
    apply(player, look);
    buildSettings();
    present(root, player.tag);
    status.textContent = renderer === 'webgl' ? 'Drag to orbit · scroll to zoom' : '';
    save();
  }
  root.addEventListener('keydown', event => {
    if (event.key === 'Escape' && !pane.hidden) {
      event.preventDefault();
      showPane(false);
      toggle.focus();
      save();
    }
  });
  root.addEventListener('click', event => {
    if (!pane.hidden && !pane.contains(event.target) && !toggle.contains(event.target)) { showPane(false); save(); }
  });
  const final = root.querySelector('[data-player-final]');
  const back = root.querySelector('[data-player-animation]');
  function flip(on) {
    root.classList.toggle('player--image', on);
    final?.setAttribute('aria-pressed', String(on));
    final?.setAttribute('aria-label', on ? 'Show animation' : 'Show final image');
    if (back) back.hidden = !on;
    showPane(false);
  }
  if (final) {
    final.setAttribute('role', 'button');
    final.setAttribute('aria-pressed', 'false');
    final.setAttribute('aria-label', 'Show final image');
    final.addEventListener('click', event => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      flip(!root.classList.contains('player--image'));
    });
    final.addEventListener('keydown', event => {
      if (event.key === ' ') { event.preventDefault(); final.click(); }
    });
    back?.addEventListener('click', () => { flip(false); final.focus(); });
  }
  function updateImage(url, id) {
    if (!final) return;
    flip(false);
    final.hidden = !url;
    final.querySelector('img')?.remove();
    if (!url) { final.removeAttribute('href'); return; }
    const image = el('img');
    image.alt = `Final image of tag #${id}`;
    image.decoding = 'async';
    image.addEventListener('error', () => { flip(false); final.hidden = true; });
    image.src = url;
    final.prepend(image);
    final.href = url;
  }
  final?.querySelector('img')?.addEventListener('error', () => { flip(false); final.hidden = true; });
  root.changeTag = (tag, imageUrl) => {
    data = orient(tag);
    player.load(data);
    canvas.setAttribute('aria-label', `Playback of tag #${data.id}`);
    present(root, player.tag);
    updateImage(imageUrl, data.id);
    if (reduceMotion) player.pause().seek(player.duration);
    else player.play();
  };
  const saved = remembered();
  // Old Technical preferences used skeleton's width ticks, not just vectors.
  if (saved?.mode === 'skeleton' && saved.layers?.includes('vectors')) saved.mode = 'hairline';
  apply(player, LOOKS.Marker);
  buildSettings();
  present(root, player.tag);
  if (reduceMotion) player.seek(player.duration);
  else player.play();
  if (saved) chooseLook(saved);
}
document.querySelectorAll('[data-gml-player]').forEach(mount);

const browse = document.querySelector('[data-browse]');
const browseRoot = browse?.querySelector('[data-gml-player]');
if (browse && browseRoot?.player) {
  const cards = [...browse.querySelectorAll('.tag-card')];
  const initialId = String(browseRoot.player.tag.id);
  const loads = new Map();
  let selection = 0;
  let selectedCard = cards.find(c => c.hasAttribute('aria-current'));
  function updateLinks(card) {
    const href = card.href;
    browse.querySelector('.player__open')?.setAttribute('aria-label', `Open tag #${card.dataset.tagId} in the full browser`);
    browse.querySelectorAll('[data-browse-open]').forEach(a => { a.href = href; });
    const download = new URL(href);
    download.pathname += '.gml';
    download.search = '';
    browse.querySelectorAll('[data-browse-download]').forEach(a => { a.href = download; });
    const at = cards.indexOf(card);
    [['[data-browse-prev]', -1], ['[data-browse-next]', 1]].forEach(([selector, direction]) => {
      const link = browse.querySelector(selector);
      if (link && cards.length > 1) link.href = cards[(at + direction + cards.length) % cards.length].href;
    });
  }
  function select(card, { push = true } = {}) {
    const request = ++selection;
    selectedCard = card;
    const href = card.href;
    if (!loads.has(href)) {
      const url = new URL(href);
      url.pathname += '.json';
      url.search = '?player=1';
      loads.set(href, fetch(url).then(response => {
        if (!response.ok) throw new Error(response.status);
        return response.json();
      }).catch(error => { loads.delete(href); throw error; }));
    }
    browseRoot.setAttribute('aria-busy', 'true');
    loads.get(href).then(data => {
      if (request !== selection) return;
      browseRoot.changeTag(data, card.dataset.playerImage);
      browseRoot.querySelector('.player__id').textContent = `#${data.id}`;
      const app = card.querySelector('.tag-card__app')?.textContent.trim();
      const who = card.querySelector('.tag-card__who')?.textContent.replace(/\s+/g, ' ').trim();
      browseRoot.querySelector('.player__context').textContent = [app, who].filter(Boolean).join(' · ');
      cards.forEach(other => other.removeAttribute('aria-current'));
      card.setAttribute('aria-current', 'true');
      updateLinks(card);
      if (push) {
        const url = new URL(location);
        url.searchParams.set('tag', data.id);
        history.pushState({ tag: data.id }, '', url);
      }
      browseRoot.removeAttribute('aria-busy');
    }).catch(() => { if (request === selection) location.href = href; });
  }
  const playerShown = () => browseRoot.offsetParent !== null;
  browse.addEventListener('click', event => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button || !playerShown()) return;
    const step = event.target.closest('[data-browse-prev], [data-browse-next]');
    if (step) {
      event.preventDefault();
      browse.step(step.hasAttribute('data-browse-prev') ? -1 : 1);
      return;
    }
    const card = event.target.closest('.tag-card');
    if (!card || card.hasAttribute('aria-current')) return;
    event.preventDefault();
    select(card);
  });
  window.addEventListener('popstate', event => {
    const id = new URL(location).searchParams.get('tag') || String(event.state?.tag || initialId);
    const card = cards.find(c => c.dataset.tagId === id);
    if (card) select(card, { push: false });
  });
  browse.step = direction => {
    if (!playerShown() || cards.length < 2) return false;
    const at = cards.indexOf(selectedCard);
    select(cards[(at + direction + cards.length) % cards.length]);
    return true;
  };
  const current = cards.find(c => c.hasAttribute('aria-current'));
  if (current) updateLinks(current);
}
// Keep the selected filmstrip cell visible without moving the document.
const rail = document.querySelector('.strip__rail');
const currentCell = rail?.querySelector('[aria-current]');
if (currentCell) rail.scrollLeft = currentCell.offsetLeft - rail.offsetLeft - (rail.clientWidth - currentCell.clientWidth) / 2;
document.addEventListener('keydown', event => {
  if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
  if (event.target.closest('input, textarea, select, button, a, summary, [contenteditable]')) return;
  if (event.key === ' ') {
    const player = document.querySelector('[data-gml-player]')?.player;
    if (!player) return;
    event.preventDefault();
    player.toggle();
  } else if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
    if (browse?.step?.(event.key === 'ArrowRight' ? 1 : -1)) { event.preventDefault(); return; }
    const link = [...document.querySelectorAll('a[data-key]')].find(a => a.dataset.key === event.key);
    if (link) { event.preventDefault(); link.click(); }
  }
});
