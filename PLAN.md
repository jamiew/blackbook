# Design refresh

The canvas is the centerpiece. One engine, canvasplayer vendored under
`public/canvasplayer/`, draws every tag: on its page, in every grid cell, on the
app cards, in the recorder.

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
