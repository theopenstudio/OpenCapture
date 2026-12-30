Setting the app up for someone? Read [SETUP.md](SETUP.md) and stop there.  
Changing the code? Go on here.

# Working on OpenCapture

OpenCapture is a private, on-device capture app for Apple Silicon Macs: speak, circle, snap or film, and use it anywhere. It was called OpenSpeech until 1.20.0. It is open source, so everything in this repository is public.

Read [README.md](README.md) first. It covers what the app does, how it behaves and how to build it. [BENCHMARK.md](BENCHMARK.md) holds the measurements and [RESEARCH.md](RESEARCH.md) the background to the model choices.

## Rapid development

OpenCapture is in rapid development. Merge and install all the time, and test in the installed app.

**This section, and the parts of the rules below about merging and installing, apply to the maintainer's own agents on the maintainer's Mac and account. A contributor's agent does not merge or install this way: follow [CONTRIBUTING.md](CONTRIBUTING.md).**

- When it builds and the tests under [Build and test](#build-and-test) pass, open the pull request, let GitHub merge it, and install the new version on the maintainer's Mac, in one go. Never ask first, and don't wait for a review. This holds for every agent, whoever passed the work on. Only the maintainer saying stop holds it back.
- **GitHub does the merging.** It takes a pull request into `main` only when two checks are green, and refuses everything else, also from an admin:
  - `Tests pass`: the tests on GitHub, about 10 minutes.
  - `Linear update`: the pull request names its Linear issue in the branch, title or body (such as ARI-1273), and somebody commented on that issue after the work began. Write there what you did. It turns green within about 2 minutes.
- Turn on auto-merge with `gh pr merge <url> --auto --merge --match-head-commit <sha>`. A new push needs the tests again. Wait for the merge, then install from `main`. A red check: read it, fix it, push. Never look for a way around it.
- Install with `python3 Scripts/install.py`. OpenCapture can stay open: the new version then waits, and the person clicks **Update ready, restart** when it suits them. Do not quit it for them. Raise the version first, because only a higher one can wait.
- The first install over a version before 1.20.0, when the app was called OpenSpeech, needs that app to be closed. Quit it the normal way and open it again. Never by force, and never during a dictation or a recording: wait for it to end.
- Something wrong after a merge: fix it forward, or revert it.
- The rules below still hold: no lost recordings, the same signing identity, and a backup until the new version launches.

## Where things are

| Path | What it holds |
|---|---|
| [SETUP.md](SETUP.md) | Setting the app up for someone |
| [CONTRIBUTING.md](CONTRIBUTING.md) | How to send a change from outside |
| `Sources/DictationCore/` | Shared logic: types, spoken commands and formatting, the hold shortcut, delivery, usage limits |
| `Sources/Studio/` | The Mac app: recording, models, widget, settings, permissions and inserting text |
| `Sources/Studio/AddOns.swift` | [Add-ons](README.md#add-ons): finding, checking, starting and stopping them, and their rows in the menu bar list |
| `Tests/` | Tests for both |
| `Scripts/` | Packaging, installing, signing, model downloads, fixtures and the live checks |
| `Resources/` | Brand images and the model list |
| `Sources/Studio/FeatureCatalog.swift` | The one list of features. The app's Features page and [FEATURES.md](FEATURES.md) are made from it |
| `site/` | The landing page: plain HTML, CSS and JavaScript, no build step. Read [site/README.md](site/README.md) |
| `Verification/` | Speech samples, references and saved results |

## Build and test

Run these from the repository root. The first build downloads the pinned source, runtime and models. See [Build and verify](README.md#build-and-verify) for requirements and the longer checks.

```sh
python3 Scripts/build-app.py --cache "$PWD/.cache" --output "$PWD/dist/OpenCapture.app"
swift test -c release --scratch-path "$PWD/.cache/build"
```

`FEATURES.md` is written from the feature catalog. A test fails when it is out of date. This writes it again:

```sh
OPENCAPTURE_WRITE_FEATURES=1 swift test -c release --scratch-path "$PWD/.cache/build" --filter FeatureTests
```

Build and install, or install a build you already have:

```sh
python3 Scripts/install.py
python3 Scripts/install.py --app "$PWD/dist/OpenCapture.app"
```

Closed, OpenCapture is replaced at once. Open, the new version waits in `~/Library/Application Support/Stilltype/Update` until the person restarts or quits. Either way the version before is kept in `Update/Old` until the new one has loaded its models, and OpenCapture then removes it. To go back before that, quit OpenCapture and move the one in `Old` to `/Applications`.

After installing, or when you stop working on a build, clean up:

```sh
python3 Scripts/clean.py
```

It leaves one OpenCapture on the Mac, the one in `/Applications`, and never touches a newer version that waits for a restart. It removes other copies, build output and old install backups, and keeps the downloaded models, settings and history. `--dry-run` shows what would go. It lists copies outside this folder but does not delete them, so remove any you made in a temporary folder or worktree. To go back to an older version, check out its commit and build it.

To read the feedback people left in the app on this Mac, run `python3 Scripts/feedback.py` (`--json` for data, `--days 7` for recent notes). It prints nothing from the dictation history. The notes are private: reword them before anything goes into a public issue, commit or pull request.

The desktop and microphone checks take over the keyboard and focus. Ask before running them on a Mac someone is using. Do not quit their running copy: [an install](#build-and-test) does not need it.

## Rules

- **Never lose a recording.** One of three seconds or more goes to Drafts unless the person discards it. A new way for a take to end must keep that promise.
- **Dictation stays on the Mac.** Never send audio, transcripts or history to a server.
- **Leave the old names in place where data depends on them:** the bundle ID `local.stilltype.studio`, `Application Support/Stilltype`, `~/.openspeech`, `~/.config/openspeech-signing` and the `app.openspeech.*` file marks. Renaming one loses permissions, history or captures.
- **Keep the signing identity private.** It lives in `~/.config/openspeech-signing`, outside this repository. Never commit, print or replace it: a new identity makes people approve the app again.
- **No secrets, personal recordings or private links** in code, fixtures, commits or issues.
- **One OpenCapture per Mac.** Install with `Scripts/install.py`, which keeps the version before until the new one has started well. Then run `Scripts/clean.py`. Stop every process you started.
- **Fix the cause and add a test** that fails without the fix.
- **Back up speed, memory and compatibility claims** with a measurement, and say which Mac it was made on.
- **Update the README in the same change** when behavior, shortcuts, settings or requirements change. Add user-visible changes to [CHANGELOG.md](CHANGELOG.md).
- **CHANGELOG.md is read inside the app.** **What's New…** shows it to the people who use OpenCapture, so write each line for them, under a `## 1.2.3` heading, as a `- ` bullet. End a line that is only for developers with `<!-- developers -->`: the app leaves it out, and GitHub does not show the mark.
- **Update the feature catalog in the same change** when a feature is new or works differently, then write `FEATURES.md` again. Explain features there and nowhere else in the app.
- **Check the license** before adding a model or library, and add its notice under `Licenses/`.
- **Work on a branch** and open a pull request. Do not commit to `main` directly.
