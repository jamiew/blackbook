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
  document.querySelectorAll('details.source[data-source-url]').forEach(details => {
    details.addEventListener('toggle', () => loadSource(details));
  });

  // Flashes start hidden; show them for four seconds.
  const flashes = document.querySelectorAll('#flash-error, #flash-notice, #flash-warning');
  flashes.forEach(flash => { flash.style.display = 'block'; });
  if (flashes.length) setTimeout(() => flashes.forEach(flash => { flash.style.display = 'none'; }), 4000);
});
