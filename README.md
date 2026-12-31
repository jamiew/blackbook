![Tag 10043, drawn at marker weight with its skeleton, speed vectors and readouts over it](public/images/about-hero.jpg)

# 000000book

An open database of motion-captured graffiti, running since 2009. Every tag is a
[GML](http://fffff.at/gml-week-graffiti-markup-language/) file: the writer's
hand as coordinates and timestamps, replayable by anyone. Writers capture and
share tags; programmers build things that read them. Live at
[000000book.com](https://000000book.com).

Rails 8.1 on Ruby 4.0 and MySQL 8.4. Assets use Propshaft and plain ES modules,
with no Node build step.

## Run it

Install Ruby from `.ruby-version`, Bundler, Docker, MySQL client development
libraries and ImageMagick first. The app runs locally; Compose runs only MySQL.

```bash
docker compose up -d      # MySQL 8.4, the version the server runs
bundle install
bin/rails db:prepare
bin/rails db:seed         # optional: updates existing development records
bin/rails server          # http://localhost:3000
bundle exec rspec         # no environment variables needed
```

`MYSQL_PORT` and `MYSQL_PASSWORD` override `config/database.yml`.
Seeds need an existing user and do not create tags or import the archive.

`bin/setup --skip-server` installs dependencies without running migrations or
clearing logs. `bin/check` runs lint and tests without editing files.
Use `bin/format [files]` separately for safe RuboCop corrections.

## The player

Keep [canvasplayer](https://github.com/jamiew/canvasplayer) outside the asset
pipeline. Fingerprinting breaks its relative imports. See `SOURCE` in the
vendored version for update instructions.

## API

- `GET /data/:id.gml`, `.json` or `.xml`. JSON includes GML; XML is metadata only.
  JSON `?preview=1` is for thumbnails; `?player=1` is the site's playback payload.
- `POST /data` with `gml=` uploads. Details in [docs/api](docs/api/README.md).

## Data safety

The archive contains irreplaceable public data. Validate the target, backups and
migration status before any deployed write. Migrations never run automatically.

## Deploy

Pushing to `main` deploys once tests and RuboCop pass. Migrations are a
deliberate `mega blackbook migrate` on the server.

## Directory maintenance

The public `/apps` directory lists approved `Visualization` records. Development
seeds do not update production. To add [Tag ASCII](https://tagascii.sergioillan.es/)
to an existing installation, obtain approval for the database write, verify the
target and backups, then run this explicitly in that installation:

```bash
RAILS_ENV=production bin/rails 'apps:add_tag_ascii[EXISTING_ADMIN_LOGIN]'
```

Replace the argument with an existing Blackbook admin login. The task creates an
approved listing, or approves an existing submission matched by name or website.
Reruns leave approved records unchanged; existing owners, metadata and artwork
are preserved. Ambiguous matches stop without writes. No tags or drawings are
changed, no images are downloaded, and no migration or seed run is needed.
The task is never run automatically during deployment.

Metadata comes from the site's title, description and Sergio Illán's interface
credit. Announcement: https://x.com/sergi_web/status/2136854563118330027.
No source repository or embedding support is asserted.

## Team

[Jamie Wilkinson](http://jamiedubs.com), [Evan Roth](https://www.evan-roth.com/),
[Theodore Watson](http://www.theowatson.com), [Chris Sugrue](http://csugrue.com/)
and [Todd Vanderlin](http://toddvanderlin.com/) of the copyleft
[F.A.T. Lab](http://fffff.at), with Flash help from
[Manolis Perrakis](http://art.manorius.com/). Contact info[at]000000book.com.
MIT licensed. Copyfree 2009 onward. "Release early, often & w/ rap music."
