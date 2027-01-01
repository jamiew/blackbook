/*
* #000000book javascript
* Jamie Wilkinson <http://jamiedubs.com>
* (cc) Free Art & Technology Lab
*/

// Fetch a tag's GML the first time its Source panel opens. Inlined, it made
// pages several hundred kilobytes heavier for something most visitors never open.
function loadSource(details) {
  const field = details.querySelector('textarea');
  if (!details.open || details.dataset.loaded || !field) return;
  details.dataset.loaded = 'true';

  fetch(details.dataset.sourceUrl)
    .then(response => {
      if (!response.ok) throw new Error(response.status);
      return response.text();
    })
    .then(body => { field.value = body; })
    .catch(() => {
      delete details.dataset.loaded; // opening it again retries
      field.placeholder = 'Could not load the GML. Use Download GML instead.';
    });
}

document.addEventListener('DOMContentLoaded', () => {
  // Navigation and filters stay visible without JavaScript.
  const compact = matchMedia('(max-width: 720px)');
  document.querySelectorAll('.compact-toggle').forEach(button => {
    const panels = button.getAttribute('aria-controls').split(' ').map(id => document.getElementById(id));
    function expand(open) {
      button.setAttribute('aria-expanded', String(open));
      panels.forEach(panel => {
        panel.hidden = !open;
        if (open && panel.matches('.chips')) revealSelection(panel);
      });
    }
    function resize() {
      button.hidden = !compact.matches;
      expand(!compact.matches);
    }
    resize();
    compact.addEventListener('change', resize);
    button.addEventListener('click', () => expand(button.getAttribute('aria-expanded') !== 'true'));
    function escape(event) {
      if (event.key !== 'Escape' || button.hidden) return;
      expand(false);
      button.focus();
    }
    [button, ...panels].forEach(element => element.addEventListener('keydown', escape));
  });

  function revealSelection(row) {
    const active = row.querySelector('[aria-current], [aria-pressed="true"]');
    if (!active || row.scrollWidth <= row.clientWidth) return;
    const offset = active.getBoundingClientRect().right - row.getBoundingClientRect().right;
    if (offset > 0) row.scrollLeft += offset + 12;
  }
  document.querySelectorAll('.sets-nav, .chips').forEach(revealSelection);

  document.querySelectorAll('details.source[data-source-url]').forEach(details => {
    details.addEventListener('toggle', () => loadSource(details));
  });

  // Flashes start hidden; show them for four seconds.
  const flashes = document.querySelectorAll('#flash-error, #flash-notice, #flash-warning');
  flashes.forEach(flash => { flash.style.display = 'block'; });
  if (flashes.length) setTimeout(() => flashes.forEach(flash => { flash.style.display = 'none'; }), 4000);
});
