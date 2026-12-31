# Set up OpenCapture

A guide for an agent whose user says "set up OpenCapture for me". People can follow it too: where it says "the person", that is you.

OpenCapture is a free, open-source app for Apple Silicon Macs: you speak and your words are pasted, and it takes pictures and videos of your screen. It does this on your Mac.

## Rules for the agent

- Say what you will do before you do it.
- Never switch off or get around Gatekeeper, the macOS check on downloaded apps. Do not remove the quarantine mark, change `spctl` settings or suggest turning a protection off.
- Never click, script or type into a permission dialog, **Open Anyway** or a password prompt. Never write to the macOS permissions database. The person does these.
- Never quit or replace a running OpenCapture without asking. An unfinished recording could be lost.
- Never upload recordings, history or captures anywhere. You do not need to open them.
- Never delete the Downloads folder or anything in it that is not from this setup.
- If a check fails, stop and say what failed.

This guide was written for version 1.25.1. For a newer release, use its own README for shortcuts, settings and models.

## 1. Check the Mac

These commands only read.

```sh
sysctl -n hw.optional.arm64                                  # 1 = Apple Silicon, also under Rosetta
sw_vers -productVersion                                      # macOS version
echo "$(( $(sysctl -n hw.memsize) / 1073741824 )) GB memory"
df -g /Applications | awk 'NR==2 {print $4 " GB free"}'
for app in /Applications/{OpenCapture,OpenSpeech,Stilltype}.app "$HOME"/Applications/{OpenCapture,OpenSpeech,Stilltype}.app; do
  [ -d "$app" ] && echo "$app $(defaults read "$app/Contents/Info" CFBundleShortVersionString)"
done
pgrep -lf '(OpenCapture|OpenSpeech|Stilltype)\.app/Contents' || echo "not running"
```

On a Mac that has none of the three apps, the output looks like this, with that Mac's numbers:

```text
1
15.5
16 GB memory
212 GB free
not running
```

| Result | What to do |
|---|---|
| The first line is not `1` | Stop. Intel Macs are not supported. |
| macOS below 15 | Stop. The person can update macOS first. |
| Less than 5 GB free | Stop and ask the person to free space. Building from source needs [more](#9-build-from-source). |
| Memory | Note it for [step 6](#6-choose-a-model). |
| OpenCapture is there | Get the version of the newest release with the first block of [step 2](#2-download), then compare. |
| Same version, or newer | Do not install the release. Tell the person which version they have. Go to [step 5](#5-check-that-it-works) only if something does not work. |
| An older OpenCapture, or OpenSpeech or Stilltype | Ask before you go on. See [step 3](#3-install). |
| Any of them is running | Leave it running. Ask before anything that needs it closed. |

## 2. Download

Steps 2 and 3 share the names `DIR`, `ZIP` and `APP`. If each of your commands runs in a new shell, write out the full paths instead.

Find the newest release and its checksum:

```sh
DIR=$(mktemp -d "$HOME/Downloads/OpenCapture-setup.XXXXXX")
curl -fsSL https://api.github.com/repos/theopenstudio/OpenCapture/releases/latest -o "$DIR/release.json"
for key in tag_name assets.0.name assets.0.size assets.0.digest assets.0.browser_download_url; do
  plutil -extract $key raw -o - "$DIR/release.json"
done
```

For 1.25.1 this prints:

```text
v1.25.1
OpenCapture-1.25.1-macOS-arm64.zip
1980426305
sha256:2c080df4807f730d02942ada4f5f02c1d198337153ad05f64a2870f6830ff7a1
https://github.com/theopenstudio/OpenCapture/releases/download/v1.25.1/OpenCapture-1.25.1-macOS-arm64.zip
```

**Tell the person this before anything is opened:** "OpenCapture is signed with the project's own certificate and is not notarized by Apple, so Apple has not scanned it. macOS will stop it the first time, and only you can allow it."

**Ask the person to download the ZIP in their browser**, from the address printed last (about 2 GB). A browser marks the file as downloaded, so macOS checks the app when it is first opened. `curl` and `gh` leave no mark, so that check would not run.

So do not download the app with `curl` or `gh`. If the person cannot use a browser on this Mac, stop here and say so, or offer to [build it from source](#9-build-from-source).

Then check the file. Set `ZIP` to where it really is: a browser may add ` (1)` to the name. macOS may ask the person whether your terminal may open Downloads.

```sh
ZIP="$HOME/Downloads/$(plutil -extract assets.0.name raw -o - "$DIR/release.json")"
[ "sha256:$(shasum -a 256 "$ZIP" | cut -d' ' -f1)" = "$(plutil -extract assets.0.digest raw -o - "$DIR/release.json")" ] && echo "checksum OK" || echo "MISMATCH: stop"
```

Expected: `checksum OK`. On a mismatch, stop. Do not unzip it.

Safari may unzip a download by itself and leave `OpenCapture.app` in Downloads. Then there is no ZIP to check. Set `APP="$HOME/Downloads/OpenCapture.app"`, skip `ditto` in step 3 and run the signature check there.

## 3. Install

Unzip with `ditto`, which keeps the download mark:

```sh
ditto -x -k "$ZIP" "$DIR/unzipped"
APP="$DIR/unzipped/OpenCapture.app"
```

Check the app:

```sh
codesign --verify --deep --strict -R='identifier "local.stilltype.studio" and certificate leaf = H"caaa75e7f6dcfd995fadea02527b257d0fd30528"' "$APP" && echo "signature OK"
defaults read "$APP/Contents/Info" CFBundleIdentifier
defaults read "$APP/Contents/Info" CFBundleShortVersionString
```

Expected:

```text
signature OK
local.stilltype.studio
1.25.1
```

The last line must be the version of the release, `tag_name` without the `v`. The long code is the certificate that 1.25.1 is signed with. If the signature does not match, stop, also for a newer release: look in that release's own SETUP.md for a new code.

Then put it in Applications, only if no OpenCapture is there: run `open -R "$APP"` and ask the person to drag **OpenCapture** onto **Applications** in Finder. Moving it in Finder lets macOS run it from its real place.

**An older version is there.** Ask first. The person quits it from its menu (never force it), then drags the new one over it. History, captures and settings stay.

**Coming from OpenSpeech:** it is the same app to macOS, so permissions, settings, history and captures stay. The person quits OpenSpeech, moves **OpenCapture.app** to **Applications** and deletes OpenSpeech.

**Coming from Stilltype:** quit and delete it the same way. History and settings stay, and macOS asks for the permissions once more.

Keep the ZIP until step 5 works. Then ask before you delete the ZIP and the `OpenCapture-setup.` folder that step 2 made. Delete only those two, never Downloads itself.

## 4. What only the person can do

Tell them one item at a time and wait. On its first start the app opens a short setup that asks for the microphone and Accessibility with **Allow** buttons. **Continue** works when both are on, and **Later** skips it.

| Step | Where | What it is for | What to say |
|---|---|---|---|
| Open Anyway | Open the app from Applications. macOS stops it. Click **Done**, not Move to Trash. Then **System Settings → Privacy & Security**, scroll down, **Open Anyway**, and confirm. [Apple's guide](https://support.apple.com/en-us/102445) | Allowing an app Apple has not notarized | "Only if you trust this download: allow it there. I cannot do this for you." |
| Microphone | **Allow** in the dialog, or in OpenCapture under **Settings → General** | Hearing you | "Click Allow when macOS asks for the microphone." |
| Accessibility | **System Settings → Privacy & Security → Accessibility**. On macOS 27 it may be called **Device Control and Data Access** | Seeing the shortcuts and pasting your words | "Turn on OpenCapture in that list." |
| Input Monitoring | Only if **Keyboard** still shows **Allow** in the app | Seeing the shortcuts | "Click Allow beside Keyboard and turn OpenCapture on." |
| Screen Recording | **System Settings → Privacy & Security** | Only for pictures and videos of the screen. Dictation works without it | "Turn this on if you want screen pictures and videos." |
| Camera | Asked when first used | Only for your face in a video | Nothing until they want it. |

macOS may ask to quit and reopen the app. The person decides when.

## 5. Check that it works

See that it runs and that the model that tidies your words is loaded:

```sh
pgrep -lf '/Applications/OpenCapture.app/Contents/MacOS/OpenCapture$'
pgrep -lf '^/Applications/OpenCapture.app/Contents/Helpers/Inference/(OpenCapture Dictation Cleanup|llama-server) ' >/dev/null && echo "tidying model loaded"
```

The first prints a number and the app's path. The second prints `tidying model loaded` when the cleanup process is running. In Activity Monitor, look for **OpenCapture Dictation Cleanup** and **OpenCapture Model Supervisor** (1.52.2 or newer). With **Verbatim**, the cleanup process does not run. The models can take a moment to load. The speech model runs inside OpenCapture. In the app, **Home** says **Ready to dictate.** when it is loaded.

Then the person tries it:

1. Open TextEdit, make a new document and click in it.
2. Hold **⌥⌘** (Option and Command) until the waveform appears.
3. Say "Hello comma John period" and let go.

Expected: **Hello, John.** in the document.

If nothing is pasted:

- Check the permission rows in **OpenCapture → Settings → General**.
- Check that the input meter moves while speaking. If not, right-click the widget, open **Microphone** and choose one.
- A card above the Dock instead of a paste: click in a text box and press **⌃⌘V**.
- Allowed, but the shortcut does nothing: the person quits OpenCapture and opens it again.
- More in the [troubleshooting table of 1.25.1](https://github.com/theopenstudio/OpenCapture/blob/v1.25.1/README.md#troubleshooting). Do not use the download link at the top of that page: it is for an older version.

## 6. Choose a model

The download works as it is, with Utter 1.7B as the standard. Choose by the Mac's memory. These are the highest sampled memory figures for 1.25.1 with the speech model, measured on a 96 GB Mac Studio with no window open ([details](BENCHMARK.md#memory)). **10 GB of memory or more is suggested for the standard. That is an estimate: no Mac with 8 GB or 16 GB was tested.**

| Memory of the Mac | Tidies your words | Extra download | Peak memory, with speech |
|---|---|---:|---:|
| 8 GB | Nothing (**Verbatim**) | none | 0.7 GB |
| 8 GB | Qwen3.5 0.8B | 0.53 GB | 1.1 GB |
| 10 GB or more | Utter 1.7B, the standard | included | 2.7 GB |

Others, if the person asks:

- **Qwen3.5 2B** (1.28 GB download, 1.8 GB): uses less memory than the standard.
- **Qwen3.5 4B** (2.74 GB download, 3.6 GB): a larger model, for a Mac with memory to spare.
- **Gemma 4 E4B** (4.22 GB download): only for rewriting, such as "make this a short email". It is loaded only for that and adds up to 4.6 GB while it works, so it suits a Mac with memory to spare.

The person clicks:

- **Verbatim:** **Settings → Words**, **Cleanup**, **Verbatim**.
- **Another model:** **Settings → Models**, **Download** beside it, then **Select** (Gemma does not need Select). Keep **Light** or **Polished** under **Settings → Words**.

## 7. Shortcuts in 1.25.1

| Keys | What happens |
|---|---|
| Hold ⌥⌘ | Dictate. Let go to paste |
| ⌥⌘ and Space | Hands-free. Tap ⌥⌘ to finish |
| Hold ⌃⌥ | Magic Capture: talk and circle things on screen |
| ⇧⌘2 | Take a picture or video of an area, window or screen |
| ⌥⌘2 | Record the screen. Press again to finish |
| ⌃⌘V | Paste the last thing again |
| Esc | Cancel |

Newer versions differ. The [README](README.md) on `main` describes the newest code. For the download, read the [README](https://github.com/theopenstudio/OpenCapture/blob/v1.25.1/README.md) and [features](https://github.com/theopenstudio/OpenCapture/blob/v1.25.1/FEATURES.md) of 1.25.1.

## 8. Files, privacy, updates and removal

| What | Where |
|---|---|
| History, settings for words, dictionary | `~/Library/Application Support/Stilltype` |
| Kept sound, drafts, downloaded models, logs | the same folder |
| Magic Captures | `~/.openspeech/shelf` |
| Screen pictures and videos | `~/Recordings/Snaps`, or folders the person chose |
| App preferences | `~/Library/Preferences/local.stilltype.studio.plist` |

The old names in these paths are on purpose. Do not rename them.

**Privacy.** Speech is turned into text on the Mac. The app goes online when you download an extra model. An app you paste into may send what you paste.

**Updates.** OpenCapture does not look for them online. To update: check that the release is newer than the installed version, download it as above, have the person quit OpenCapture, and drag the new app into Applications.

**Removal.** Ask what to keep. History, sound and captures cannot be brought back once deleted.

1. The person quits OpenCapture and moves it from Applications to the Trash.
2. After a yes for each, move to the Trash: `~/Library/Application Support/Stilltype`, `~/.openspeech`, and the pictures and videos in `~/Recordings/Snaps` or the folder they chose. Other files may be in there too, so let the person pick them in Finder.
3. `defaults delete local.stilltype.studio` removes the preferences.
4. The person removes OpenCapture from the lists under **System Settings → Privacy & Security** (select it, click **−**).
5. If you built from source, see the signing folder below.

## 9. Build from source

The code on `main` is newer than the download. Needs:

- Apple Silicon, macOS 15 or later
- Swift 6.4 or later, from Apple's Command Line Tools (`xcode-select --install`, the person confirms) or Xcode. Check with `swift --version`
- Python 3 (`python3 --version`)
- About 10 GB of free space. A build took 5 GB, tests and installing need more
- Internet for the first build: about 2.1 GB, mostly the speech and tidying models

**Compare versions before you build to install.** `CFBundleShortVersionString` in `Scripts/build-app.py` or the top of [CHANGELOG.md](CHANGELOG.md) says what `main` builds. If the installed one is the same or higher, do not install: with OpenCapture closed, the install script does not stop a lower version.

**Ask before the first build.** See if `~/.config/openspeech-signing` is already there, and remember the answer. If it is, the build uses it. If not, the build creates it: a signing certificate with its key, in its own keychain. macOS ties the permissions to it. Keep the folder private: whoever has it can sign code that gets this app's permissions.

```sh
git clone https://github.com/theopenstudio/OpenCapture.git
cd OpenCapture
python3 Scripts/build-app.py --cache "$PWD/.cache" --output "$PWD/dist/OpenCapture.app"
python3 Scripts/fixtures.py "$PWD/Verification"
swift test -c release --scratch-path "$PWD/.cache/build"
```

The build ends by printing the path of the app. It took 2.5 minutes on an M3 Ultra, and longer on a smaller Mac or a slow connection. The last two lines are the tests. You need them to change the code, not to set up the app. `fixtures.py` makes the spoken test files with the macOS `say` command.

**Install only with the person's yes**, because it replaces the installed app:

```sh
python3 Scripts/install.py --app "$PWD/dist/OpenCapture.app"
```

- If OpenCapture is open, a higher version waits until the person clicks **Update ready, restart**. It is not quit for them.
- If the installed app is the download, the script stops and changes nothing: your build is signed with a different certificate. Replacing it then means the person drags it over in Finder, with OpenCapture closed, and gives the permissions again.
- `python3 Scripts/clean.py` removes other copies, build output and old install backups. Run it with `--dry-run` first and show the list.

**Without creating a certificate**, add `--identity -` to the `build-app.py` line. The price: each new build is a new app to macOS, so the permissions have to be given again. Install it with the `--app` line above.

To remove the certificate later: only if this setup created it, no app built with it is still used, and the person says yes. It cannot be brought back, and a new one means giving the permissions again.

```sh
security delete-keychain "$HOME/.config/openspeech-signing/signing.keychain-db"
rm -rf "$HOME/.config/openspeech-signing"
```

## What to tell the person at the end

- Which version is installed, and where.
- That it is not notarized, and that they allowed it themselves.
- Which permissions are on, and what still waits for them.
- Hold ⌥⌘ to dictate, and the other shortcuts they need.
- Which model tidies their words, and that the memory advice is an estimate.
- Where their captures are kept, and that old unpinned ones go to the Trash: at most 7 days, the newest 50.
- It does not update itself.
