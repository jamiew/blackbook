# Design refresh

The canvas is the centerpiece. One engine, canvasplayer vendored under
`public/canvasplayer/`, draws every tag: on its page, in every grid cell, on the
app cards, in the recorder.

## Done

- Security: Rails 8.1.4.1, Rack 3.2.8, Nokogiri 1.19.7 and net-ssh
  7.3.10 replace vulnerable releases.
- Activity and profiles skip notifications for removed models without deleting
  archived rows. Backup, resync and rehearsal scripts fail closed on unsafe
  inputs and failed checks; production execution still needs a separate review.
  Isolated resync specs cover failed marker, SSH and SQL checks without
  connecting to a server.
- Dependencies: Ruby 3.4.12, compatible gem updates and current CI actions.
  Authlogic is test-only. Keep JSON 2 and dependency-constrained major versions;
  retain canvasplayer 6.0.1 because upstream removes existing rendering modes.
- Cleanup: checks no longer edit files, formatting uses safe corrections, and
  setup no longer runs migrations or clears logs. Empty initializer templates
  are gone; API and deployment docs describe current behavior.

- Chrome: instruments row gone, logo given height, `/apps` rebuilt and fixed.
- Engine: canvasplayer 6.0.1 vendored with `SOURCE`; `player.js` is the glue.
- Viewer: id in the head, filmstrip of neighbours, metadata tiles, About rebuilt
  around a hero composed from tag 10043.
- Browse: `/` and `/data` play one tag beside the grid; click or `←`/`→` loads
  it in place; four layouts from the masthead switch; combinable chips.
- Apps: `source_url`, chips, every card and page playing the app's newest tag.
- Upload: capture apps, a GML recorder, form and API.
- Search and social: descriptions, canonical, cards, `sitemap.xml`, skip link,
  JSON-LD for the site, archive, tags, apps and docs, docs as markdown, a web
  manifest, and a request spec over all of it.
- Cleanup: dead icons, placeholders, the ga.js partial, an unused view and a
  stale spec gone; docs rewritten short.
- The logo without its tagline (Glif variations were tried and dropped);
  headlines smaller, in Fraunces italic to match; a quiet front page; prev/next
  on the browse player, which plays on to the next tag like a slideshow.
  Themes and chrome switches were tried and dropped.

- Curation: Featured contains only hand-picked tags; NYC uses explicit selections
  of KATSU, Jesus Saves and SEEN. TEMPT1 follows the artist’s archive account,
  not all EyeWriter uploads. Latest is separate; Popular is removed.
- Sets have page links, their own totals, canonical URLs and structured data.
  The home intro is shorter, the duplicate signup action is gone, and browse
  tiles have a 20% larger minimum width.
- Featured, Latest and All Data are the primary navigation on the left.
  Named collections sit separately on the right and wrap below on mobile.
- The homepage wall tops out at three columns. Featured adds TEMPT1, She and
  ARKIN captures to the original six picks.

- The large player shows the final image below playback, on browse and tag
  pages. Switching tags replaces the image or hides it when none is attached.
- Dedicated tag pages crossfade briefly between drawings where the browser
  supports native page transitions, unless reduced motion is preferred.
- Tag details sit to the right of the player above 1080px and stack below it
  on smaller screens.
- Player height follows the viewport, short windows scroll instead of pinning
  controls offscreen, and navigation and readouts wrap on narrow screens.
- Legacy EyeWriter files replay every drawing section instead of raising 500s.
  The Tempt1 set includes original captures whose account ownership is missing.
- Unsupported front-page formats return 406 instead of raising a 500.
- Repeated exceptions email on the first and tenth occurrence per hour, per
  app process, instead of on every failing request.

## Next

- [ ] Review more writer captures against [Evan Roth’s archive](https://www.evan-roth.com/~/works/graffiti-analysis/)
      and its [original project site](https://archive.evan-roth.com/www/sites/graffitianalysis.com/).
      Roth documents SEEN, TWIST, AMAZE, KETONE, JONONE and KATSU.
      Confirm file provenance and reuse terms before importing new work.

- [ ] `./script/rehearse-migrations.sh` for `add_views_count_to_tags` too.

- [ ] `./script/rehearse-migrations.sh` for `add_source_url_to_visualizations`
      before it ships. Needs SSH to production.
- [ ] Cards and stills for tags with no attachment. `gml2img.py` in the tempt1
      worktree already ports the marker model to SVG. Backfilling production
      needs its own approval.
- [ ] Legacy forms: `tags/_form`, `tags/validator`, `users/{edit,new}`,
      `user_sessions/new`, `home/_notifications`, `favorites/index`.
- [ ] Request specs for the remaining pages; an accessibility sweep with a tool.
- [ ] Maybe: fetch `/data/:id.gml` and `parse()` on the client instead of
      inlining `player_data`. One parser, but 614KB against 70KB per page
      until the proxy gzips.
