# Security

## Report a problem in private

Use GitHub's private vulnerability reporting: [report a vulnerability](https://github.com/theopenstudio/OpenCapture/security/advisories/new). Do not open a public issue for it.

Say which version, which macOS, what an attacker can do and the steps to see it. A small example helps.

## What counts

- Audio, transcripts, history or captures leaving the Mac, or readable by another user of the Mac.
- A way for a website, a file or another app to make OpenCapture record, paste, press keys or run code.
- A way to use the permissions OpenCapture has been given.
- An update, add-on or model accepted without the checks it should pass.
- A problem in the build or install scripts, or the GitHub workflow, that could put other code on someone's Mac.

That the app is not notarized is known. So is that anyone who has the private key of a signing certificate can sign code with it.

## Versions that get fixes

The newest release and the `main` branch. Older versions do not get fixes.

## Keep out of public issues

Details of a vulnerability that is not fixed yet, and anything private: recordings, transcripts, screen captures, history files, keys or passwords.
