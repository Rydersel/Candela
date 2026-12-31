# Candela website

Candela's landing, Privacy, Terms, Docs, Guides and Research pages, built with Vite + React + TypeScript
and hosted on Cloudflare Pages.

```sh
npm install
npm run dev       # local dev with HMR
npm test          # interaction and accessibility regression tests
npm run build     # static output in dist/, deployable anywhere (base is './')
npm run preview   # serve the production build locally
npm run analytics:report -- --days 7
npm run analytics:report -- --days 30 --format csv
npm run analytics:report -- --days 30 --format html --open   # local dashboard
```

The report reads D1 over the REST API: set `CLOUDFLARE_ACCOUNT_ID`,
`CANDELA_ANALYTICS_DATABASE_ID` and a `CLOUDFLARE_API_TOKEN` that has D1 read
permission. The HTML format writes one self-contained page to the temp
directory and prints its path; `--open` also opens it in the default browser.

App update checks count requests for the update feed. A Mac can check
repeatedly, and offline Macs or people who disable automatic checks may be
absent. These counts cannot tell us how many people use or installed Candela.

- Totals and charts include the current partial UTC day.
- The daily average uses the previous seven complete UTC days, even in the
  7-day report. A missing day could mean zero checks or a gap in collection,
  so the average is unavailable (blank in CSV) unless all seven have data.
- Each version’s share is its percentage of yesterday’s checks in UTC,
  including `other` in the total. If yesterday has no checks, the report
  omits shares instead of falling back to an older day.

`scripts/check-copy.sh` gates em dashes and leftover placeholder assets.
`functions/` contains the narrow Pages Function surface for Markdown content
negotiation, the anonymous 24-hour analytics funnel, and fixed release/GitHub
redirects. `migrations/` is the D1 schema. `analytics-worker/` finalizes
seven-day pseudonymous records into thresholded anonymous rollups.

Guides are Markdown files under `src/content/guides/`, one per page, with a
frontmatter block the build validates (title, description, published,
updated, the macOS version the page was checked on) and an optional `order`
key that sequences the index, defaulting to 100. The build renders them into
`dist/guides/`, writes a Markdown twin beside each page for clients that ask
for `text/markdown`, and generates `sitemap.xml` from the route list.

## Product documentation

The site builds `/docs/` from the repository’s `docs/guide/` Markdown. Keep
links relative to the source file so they work on GitHub too. Register a
new page in `scripts/docs.mjs` under its sidebar group. The build checks
internal links, renders HTML and Markdown, and writes the local search
index. Search loads the index once when opened. Queries stay in the browser.

Run `npm run build` followed by `npm run preview` to check the static
pages. On `/docs/awake/` the level-three examples become switchable
commands in the browser. They remain ordinary sections in Markdown and
with JavaScript disabled.

## Cloudflare setup

The Pages and Worker configurations are checked in as `wrangler.jsonc` and
`analytics-worker/wrangler.jsonc`. Production and preview bind separate D1
databases as `ANALYTICS_DB`.

Set this secret without committing it:

```sh
npx wrangler pages secret put ANALYTICS_SIGNING_KEY --project-name candela-site
```

The signing value must be a freshly generated high-entropy secret. Production
and preview must not share it.

`/download` needs no configuration: it reads `public/appcast.xml`, takes the
highest version listed, and redirects to the disk image beside that item's
enclosure (the same URL with `.dmg` in place of `.zip`). A release is live on
the download buttons the moment its appcast item deploys. If the feed cannot
be read, the redirect lands on the GitHub releases page instead.

Apply and deploy from this `site/` directory. Running the Pages deploy from the
repository root omits `site/functions` and silently produces a static-only
deployment.

```sh
npm run d1:migrate:local
npm run d1:migrate:remote
npx wrangler deploy --config analytics-worker/wrangler.jsonc
npm run build
npx wrangler pages deploy dist --project-name candela-site --branch main
```

The public Cloudflare Web Analytics site tag is checked into `.env.production`
as `VITE_CLOUDFLARE_WEB_ANALYTICS_TOKEN`. Cloudflare must remain in manual
snippet mode: the browser bootstrap inserts the beacon only when
`candela_analytics=off` is absent.

The report command requires a separate read-only token in
`CLOUDFLARE_API_TOKEN` plus `CLOUDFLARE_ACCOUNT_ID` and
`CANDELA_ANALYTICS_DATABASE_ID`. It never prints those values.

## Release verification

- Pages deployment metadata reports `uses_functions: true`.
- `curl -H 'Accept: text/markdown' https://candela.fyi/` returns Markdown.
- `/privacy/` describes both analytics systems and exposes the opt-out.
- `/github?placement=hero` redirects to the fixed repository URL.
- Videos and hashed assets bypass Functions and preserve immutable caching and
  byte-range responses. The appcast is the one static file routed through
  Functions, for the update-check count; its headers should match production's
  on a preview deploy before that change ships.
- `curl -sI https://candela.fyi/download` redirects to the disk image of the newest appcast item, and that disk image exists on the release.
- `curl -A 'Candela/0.0.0 Sparkle/2.9.6' https://candela.fyi/appcast.xml` returns the feed unchanged, and the report's "App update checks" count moves by one under `other` (a version the feed does not list, so the real versions stay clean). The proof that the shipped app is counted is a deployed build checking in and its version moving.
- `/guides/` lists every guide, and `curl -H 'Accept: text/markdown' https://candela.fyi/guides/<slug>/` returns Markdown.
- The guide placement migration has been applied (`npm run d1:migrate:remote`) before the deploy that first sends `placement=guide`.
- A Search Console domain property for candela.fyi is verified and receiving data before the guides section is announced anywhere.


## Research publication

Articles share the prerender pipeline with guides. Set `section: research` and
`author` in frontmatter to publish under `/research/` with a visible byline.
The build lists research after the tutorials at `/guides/#research` and generates
article HTML and Markdown, canonical and social metadata, Article/Breadcrumb
structured data, sitemap and `llms.txt`.
Keep `/research/*` in `public/_routes.json` so Pages runs Markdown content
negotiation in production. The former OLED guide URL redirects permanently to
`/research/reverse-engineered-oled-monitor/`.

After deployment, verify that Guides and the article serve HTML and Markdown,
the article is in the sitemap, and the old listing and guide URLs redirect.
Deploy from a clean checkout of merged `main`, from this `site/`
directory, with `npx wrangler pages deploy dist --project-name candela-site --branch main`.
