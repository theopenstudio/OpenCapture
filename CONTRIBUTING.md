# Contributing

Thank you for helping. By taking part you agree to the [code of conduct](CODE_OF_CONDUCT.md).

## What helps

- A bug report with the version, the Mac and the steps.
- A fix with a test that fails without it.
- Results from a Mac we have not tested, above all with 8 GB or 16 GB of memory.
- Clearer docs.

For a new feature or a new model, open an issue first, so we can talk about it before you build it. Security problems go to [SECURITY.md](SECURITY.md), not to a public issue.

## Set up

You need an Apple Silicon Mac, macOS 15 or later, Swift 6.4 or later and Python 3. The first build downloads about 2.1 GB and creates a signing certificate in `~/.config/openspeech-signing`. [SETUP.md](SETUP.md#9-build-from-source) has the details, also how to build without the certificate.

Read [AGENTS.md](AGENTS.md) for where things are and the rules of the code. Its **Rapid development** section is for the maintainer's own agents, not for contributors.

Build:

```sh
python3 Scripts/build-app.py --cache "$PWD/.cache" --output "$PWD/dist/OpenCapture.app"
```

Test:

```sh
python3 Scripts/fixtures.py "$PWD/Verification"
swift test -c release --scratch-path "$PWD/.cache/build"
python3 -m unittest discover Tests
```

The desktop and microphone checks in the [README](README.md#build-and-verify) take over the keyboard and focus. Run them only when you are not using the Mac for anything else.

## Send a pull request

1. Fork the repository and work on a branch.
2. Make one change at a time, with its test.
3. Update the README when behavior, shortcuts, settings or requirements change, and add what users will notice to [CHANGELOG.md](CHANGELOG.md).
4. For a new or changed feature, edit `Sources/Studio/FeatureCatalog.swift`, then write `FEATURES.md` again ([how](AGENTS.md#build-and-test)).
5. Open the pull request against `main` and say how you checked it. The maintainer raises the version number.

## The checks on GitHub

`main` takes a pull request only when two checks are green:

- **Tests pass** runs the Swift and Python tests. It takes about 10 minutes. A few tests are turned off on GitHub's small virtual Mac and run only on a real one. If this is your first pull request here, a maintainer may have to start the run.
- **Linear update** asks that the pull request names an issue in the maintainers' tracker with a note on the work. You do not need access, and you do not have to do anything: a maintainer handles this for pull requests from outside.

## Privacy

- Dictation stays on the Mac. No change may send audio, transcripts or history to a server.
- Put no secrets, personal recordings, private links or real names from your history into code, fixtures, commits or issues. Use made-up text in examples.
- Do not attach `~/Library/Application Support/Stilltype` or your captures to anything.

## Licences

The code is under the [MIT licence](LICENSE), and what you contribute is under it too. Models, libraries and test sound keep their own licences. Before you add one, check that its licence allows it to be shared, and add its notice under [Licenses/](Licenses/ATTRIBUTION.md).
