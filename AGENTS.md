# Working on OpenSpeech

OpenSpeech is a private, on-device dictation app for Apple Silicon Macs. It is open source, so everything in this repository is public.

Read [README.md](README.md) first. It covers what the app does, how it behaves and how to build it. [BENCHMARK.md](BENCHMARK.md) holds the measurements and [RESEARCH.md](RESEARCH.md) the background to the model choices.

## Rapid development

OpenSpeech is in rapid development. Merge and install all the time, and test in the installed app.

- When it builds and the tests under [Build and test](#build-and-test) pass, merge the pull request to `main` and install the new version on the maintainer's Mac, in one go. Never ask first, and don't wait for a review. This holds for every agent, whoever passed the work on. Only the maintainer saying stop holds it back.
- If OpenSpeech is open, quit it the normal way for the install and open it again. Never by force, and never during a dictation or a recording: wait for it to end.
- Something wrong after a merge: fix it forward, or revert it.
- The rules below still hold: no lost recordings, the same signing identity, and a backup until the new version launches.

## Where things are

| Path | What it holds |
|---|---|
| `Sources/DictationCore/` | Shared logic: types, spoken commands and formatting, the hold shortcut, delivery, usage limits |
| `Sources/Studio/` | The Mac app: recording, models, widget, settings, permissions and inserting text |
| `Tests/` | Tests for both |
| `Scripts/` | Packaging, signing, model downloads, fixtures and the live checks |
| `Resources/` | Brand images and the model list |
| `Sources/Studio/FeatureCatalog.swift` | The one list of features. The app's Features page and [FEATURES.md](FEATURES.md) are made from it |
| `Verification/` | Speech samples, references and saved results |

## Build and test

Run these from the repository root. The first build downloads the pinned source, runtime and models. See [Build and verify](README.md#build-and-verify) for requirements and the longer checks.

```sh
python3 Scripts/build-app.py --cache "$PWD/.cache" --output "$PWD/dist/OpenSpeech.app"
swift test -c release --scratch-path "$PWD/.cache/build"
```

`FEATURES.md` is written from the feature catalog. A test fails when it is out of date. This writes it again:

```sh
OPENSPEECH_WRITE_FEATURES=1 swift test -c release --scratch-path "$PWD/.cache/build" --filter FeatureTests
```

After installing a build and checking that it launches, or when you stop working on one, clean up:

```sh
python3 Scripts/clean.py
```

It leaves one OpenSpeech on the Mac, the one in `/Applications`. It removes other copies, build output and old install backups, and keeps the downloaded models, settings and history. `--dry-run` shows what would go. It lists copies outside this folder but does not delete them, so remove any you made in a temporary folder or worktree. To go back to an older version, check out its commit and build it.

To read the feedback people left in the app on this Mac, run `python3 Scripts/feedback.py` (`--json` for data, `--days 7` for recent notes). It prints nothing from the dictation history. The notes are private: reword them before anything goes into a public issue, commit or pull request.

The desktop and microphone checks take over the keyboard and focus. Ask before running them on a Mac someone is using. Quitting the running copy is fine only for an install, as [Rapid development](#rapid-development) says.

## Rules

- **Never lose a recording.** One of three seconds or more goes to Drafts unless the person discards it. A new way for a take to end must keep that promise.
- **Dictation stays on the Mac.** Never send audio, transcripts or history to a server.
- **Keep the signing identity private.** It lives in `~/.config/openspeech-signing`, outside this repository. Never commit, print or replace it: a new identity makes people approve the app again.
- **No secrets, personal recordings or private links** in code, fixtures, commits or issues.
- **One OpenSpeech per Mac.** Keep the backup you make during an install only until the new version launches, then run `Scripts/clean.py`. Stop every process you started.
- **Fix the cause and add a test** that fails without the fix.
- **Back up speed, memory and compatibility claims** with a measurement, and say which Mac it was made on.
- **Update the README in the same change** when behavior, shortcuts, settings or requirements change. Add user-visible changes to [CHANGELOG.md](CHANGELOG.md).
- **Update the feature catalog in the same change** when a feature is new or works differently, then write `FEATURES.md` again. Explain features there and nowhere else in the app.
- **Check the license** before adding a model or library, and add its notice under `Licenses/`.
- **Work on a branch** and open a pull request. Do not commit to `main` directly.
