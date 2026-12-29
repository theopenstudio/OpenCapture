# The OpenCapture landing page

One page of plain HTML, CSS and JavaScript. No build step and no dependencies.

**It is not online. It does not go online until the maintainer says yes.** The address in
`site.json`, `https://opencapture.dev`, is a placeholder: that domain has not been bought.

## Look at it

    python3 -m http.server -d site 4173

Then open http://localhost:4173. Add `?still` to see the page without motion.

## Check it

    node --test site/tests/

## What is where

| Path | What it holds |
|---|---|
| `index.html` | The whole page, with its words |
| `404.html` | The page for a wrong address |
| `site.json` | Facts that change: address, release, PostHog key |
| `css/`, `js/` | `base.css` and `motion.js` run the page, one pair of files per scene, `pill.*` draws the recording pill |
| `js/count.js` | Counts visits and download clicks |
| `img/`, `fonts/` | Pictures and letters. [img/SOURCES.md](img/SOURCES.md) says where each came from |
| `tools/` | Makes the pictures |
| `tests/` | The checks |
| `robots.txt`, `sitemap.xml`, `llms.txt` | For search engines and assistants |

## A new release

1. Put the version, address, size in bytes, size in words and SHA-256 in `site.json`.
   `gh release view v<version> --json assets` shows them.
2. In `index.html`, replace the old version, download address and size everywhere. They are in the
   buttons, the small print, the "What your Mac needs" text and the JSON-LD in the head.
3. Do the same in `llms.txt`.
4. Check the claims on the page against the new release, then run the check. It fails where
   `index.html` and `site.json` disagree.

If you change a question or an answer, change it in the JSON-LD too. The check compares them.

## Pictures

`tools/make-pictures.py` writes most of `img/`. It needs two folders of source material that are
not in this repository; its first lines say how to run it.

The share picture is `tools/share.html`. After changing it, run `site/tools/share.sh` and look at
`img/share.jpg`.

## Replace the recording pill

The pill is one part: `js/pill.js` draws it and `css/pill.css` styles it. Keep what the top of
`js/pill.js` says it offers (`makePill`, `set`, `wave`, `SIZES`) and the scenes keep working.

## Counting

`js/count.js` does nothing and loads nothing without a key, on localhost, or opened as a file.
To switch it on:

1. Make a PostHog project and switch on cookieless mode in its settings. Without that, every
   event is dropped.
2. Put the project key in `site.json` and in the `count-key` meta tag.
3. On the host, forward `/ingest/static/*` and `/ingest/array/*` to
   `https://us-assets.i.posthog.com`, and the rest of `/ingest/*` to `https://us.i.posthog.com`.

It sends `$pageview`, `scroll_depth`, `cta_click`, `download_click` and web vitals. No cookies,
no names, no email addresses.

## Before going online

- Buy a domain, or change the address in `site.json`, `index.html`, `robots.txt`, `sitemap.xml`
  and `llms.txt`.
