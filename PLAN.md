# Design refresh

The canvas is the centerpiece. One engine, canvasplayer vendored under
`public/canvasplayer/`, draws every tag: on its page, in every grid cell, on the
app cards, in the recorder.

## Done

- Security: Rails 8.1.4.1, Rack 3.2.8, Nokogiri 1.19.7 and net-ssh 7.3.10
  replace vulnerable releases.
- Activity and profiles skip notifications for removed models without deleting
  archived rows. Backup, resync and rehearsal scripts fail closed on unsafe
  inputs and failed checks; production execution still needs a separate review.
  Isolated resync specs cover failed marker, SSH and SQL checks without
  connecting to a server.
- Dependencies: Ruby 4.0.10, JSON 3 and current gems. The Gemfile lists only
  the Rails frameworks in use, so Action Cable, Mailbox and Text (and their
  websocket gems) are gone; Active Storage's upload endpoints are closed.
  Responders, Authlogic and invisible_captcha are gone too; the legacy scrypt
  spec uses a hash Authlogic recorded. The dead signup page and its mailer,
  the broken `gml_objects` tasks and the finished TEMPT1 importer are removed.
- Tooling: checks no longer edit files, formatting uses safe corrections, and
  setup no longer runs migrations or clears logs.
- Cleanup: dead icons, placeholders, the ga.js partial, an unused view and a stale
  spec are gone. Docs are short and describe current behavior.
- Privacy: internal runbooks are neither tracked nor served, and deployment
  hostnames come from external configuration.
- Legacy forms (tag upload and edit, validator, settings, login, password
  reset) and the activity list use the current page and form styles. Views
  carry no inline styles.

- Chrome: instruments row gone, logo given height, `/apps` rebuilt and fixed.
- Engine: canvasplayer 6.0.1 vendored with `SOURCE`; `player.js` is the glue.
- Viewer: id in the head, filmstrip of neighbours, metadata tiles, About rebuilt
  around a hero composed from tag 10043.
- Browse: `/` keeps the featured player beside its wall. `/data` and named
  `/data/:collection` views use a larger, quieter full-width grid.
- Apps: `source_url`, chips, archive-use ranking and real artwork before
  live-tag fallbacks.
- Upload: capture apps, a GML recorder, form and API.
- Upload API answers plain-HTTP posts again: Fat Tag posts to `http://` and
  never followed the HTTPS redirect, so uploads were lost from the Megatron
  move until Dec 7. ImageMagick warnings no longer reach the logs.
- Log cleanup: Favorite is a form so crawlers stop GETting it (half of all
  404s), the 2009 logo old pages embed is back, and `?has=still` tag pages
  dropped from ~1s of database time to ~7ms with a join-order hint.
- Search and social: descriptions, canonical, cards, `sitemap.xml`, skip link,
  JSON-LD for the site, archive, tags, apps and docs, docs as markdown, a web
  manifest, and a request spec over all of it.
- Dataset metadata now identifies one canonical archive node with its
  description, MIT license and F.A.T. Lab creator for search engines.
- Production images install current Debian security updates during each build.
- The logo without its tagline (Glif variations were tried and dropped);
  headlines smaller, in Fraunces italic to match; a quiet front page; explicit
  previous/next controls that keep the selected tag in place. Themes and chrome
  switches were tried and dropped.

- Curation: Featured holds only hand-picked tags; NYC uses explicit selections
  of KATSU, Jesus Saves and SEEN. TEMPT1 follows the artist's archive account,
  not all EyeWriter uploads. Latest is separate; Popular is removed.
- Sets have their own `/data/:collection` pages, totals, canonical URLs and
  structured data. The one-line home intro keeps the drawings above the fold.
- Featured, Latest and All Data are the primary navigation on the left. Every
  non-featured tab opens the full archive grid; named collections sit on the
  right and wrap below on mobile.
- The homepage wall tops out at three columns. Featured adds TEMPT1, She and
  ARKIN captures to the original six picks.

- Final images sit inside the player as a muted preview. Tap to swap image and
  animation without moving the page.
- Tag pages prefetch adjacent tags and crossfade briefly between drawings where
  supported, unless reduced motion is preferred.
- Tag details sit right of the player above 1080px and stack below it on
  smaller screens.
- Player height follows the viewport, not the drawing. The filmstrip stays
  above it; collection and filtered-data context follow links between tags.
- Marker, Technical, 3D and Wild offer different views of the same capture.
  Technical keeps vectors without width ticks; settings open from a gear.
- A small motion chart shows recorded drawing speed beside the tag details.
- Docs start with GML, its example player and specifications; the API has its
  own section. About pairs its introduction with a smaller featured-image collage.
- Applications list the most-used capture apps first, with tag counts, their
  original artwork and a shared GML fallback where artwork is missing.
- Thumbnail replays keep a faint finished drawing under the moving line.
- The browser drawing pad fits the viewport; capture-app cards carry their
  original archive images and have more space around the drawing section.
- Legacy EyeWriter files replay every drawing section instead of raising 500s.
  The Tempt1 set includes original captures whose account ownership is missing.
- Unsupported front-page formats return 406 instead of raising a 500.
- Malformed legacy GML metadata and hostile pagination values no longer turn
  otherwise readable pages into 500s.
- A final image whose filename has an apostrophe no longer breaks its tag
  page's link-preview card.
- Every unhandled exception is appended to `log/exceptions.log` as one JSON
  line with its request, so none are lost to email throttling or log rollover.
- Repeated exceptions email on the first and tenth occurrence per hour, per app
  process, not on every failing request.
- Graffiti Analysis: Evan Roth's official 36-artist tag gallery has a
  checksum-verified, idempotent importer with original images and attribution.
  The official gallery and clearly labeled 000000book curations are full-grid
  collections; Featured picks its player tag at random.
- Link previews: tags without a final image, collections, profiles and apps
  without artwork use a server-drawn 1200x630 card (`/data/:id/card.png`).
- Copy says "tags", not "archived tags". 404s, including tags whose GML file is
  gone, no longer log backtraces or send exception mail.
- Production data, 2026-12-01: Paperclip images attached to Active Storage
  (3,209 files are missing on the new host, so those tags have no still). 767
  tags with no drawable point deleted; backups are in the server's backup dir.
- Crawlers: filter chips are nofollow and robots.txt keeps bots off filtered
  `/data` combinations, which were most of the load and caused 502s.
- Device pairing is off: a device key no longer assigns uploads or existing
  tags to an account. Tags already claimed stay with their accounts; the
  `iphone_uniquekey` column is unused until a migration drops it.

## Next

- [ ] `./script/rehearse-migrations.sh` for `add_views_count_to_tags`.
- [ ] `./script/rehearse-migrations.sh` for `add_source_url_to_visualizations`
      before it ships. Needs SSH to production.
- [ ] More app capacity: one Puma process on a 2-CPU, 1GB container saturates
      under crawler traffic. A second worker needs more memory.
- [ ] Request specs for the remaining pages; an accessibility sweep with a tool.
- [ ] Maybe: fetch `/data/:id.gml` and `parse()` on the client instead of
      inlining `player_data`. One parser, but 614KB against 70KB per page
      until the proxy gzips.
