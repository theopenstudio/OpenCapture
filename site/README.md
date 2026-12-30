# The OpenCapture landing page

One page of plain HTML, CSS and JavaScript. No build step and no dependencies.

It is online at [opencapture.io](https://opencapture.io). `site.json` holds the address.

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
| `film/` | The film in the hero |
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

The talking face from commit 01b441e (the speech icon in `index.html`, `js/pill.js` and `css/pill.css`)
goes in when the public version has it.

The memory numbers are in `site.json` too. Measure them again for a new release.

If you change a question or an answer, change it in the JSON-LD too. The check compares them.

## Pictures

`tools/make-pictures.py` writes most of `img/`. It needs two folders of source material that are
not in this repository; its first lines say how to run it.

The share picture is `tools/share.html`. After changing it, run `site/tools/share.sh` and look at
`img/share.jpg` and `Resources/Brand/social-preview.png`. The second is the preview picture on GitHub,
made from `tools/social.html`. Upload it by hand in the repository settings, under Social preview.

## The film

`film/evolution.mp4` plays in the hero. `js/scene-catch.js` starts it without sound, because browsers
allow nothing else, and only while it is on screen. Its words are in the picture, so it works in
silence. "Play with sound" starts it again from the beginning. With less motion asked for, or `?still`,
it waits for a click.

To put in another one (1280 wide, under 16 MB):

    ffmpeg -i film.mp4 -vf "hqdn3d=3:2:5:5,scale=1280:720" -c:v libx264 -preset slow -crf 32 -g 96 \
      -pix_fmt yuv420p -c:a aac -b:a 128k -map_metadata -1 -movflags +faststart site/film/evolution.mp4

Then make `img/film-start.avif` from its opening picture, and check the length in the JSON-LD.

## Replace the recording pill

The pill is one part: `js/pill.js` draws it and `css/pill.css` styles it. Keep what the top of
`js/pill.js` says it offers (`makePill`, `set`, `wave`, `SIZES`) and the scenes keep working.

## Counting

`js/count.js` does nothing and loads nothing without a key, on localhost, or opened as a file.
The key is in `site.json` and in the `count-key` meta tag. It can only send events, so it is safe
in public. Cookieless mode has to stay on in the PostHog project: without it, every event is
dropped. `vercel.json` forwards `/ingest/*` to PostHog.

It sends `$pageview`, `scroll_depth`, `cta_click`, `download_click`, `film_watched` (a quarter, half,
three quarters or all of the film, with or without sound) and web vitals. No cookies,
no names, no email addresses.

## Put a change online

Merge it first. Then, from `site/`, with access to the Vercel project `opencapture`:

    vercel deploy --prod

A merge does not publish by itself. `vercel.json` holds the forwarding and the caching. The
`www` redirect is set on the domain in the Vercel project. `.vercelignore` keeps the tests, tools and notes off the site.
