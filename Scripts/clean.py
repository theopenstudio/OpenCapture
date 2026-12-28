#!/usr/bin/env python3
"""Leave one OpenCapture on this Mac: the installed app.

Removes the app copies, build output and old install backups that building and
installing leave behind. Keeps the downloaded models and runtime, so the next
build needs no network, and never touches settings, recordings or history. A
newer version that waits for a restart stays, and so does the version before it.
"""
import argparse, os, pathlib, plistlib, re, shutil, subprocess, sys

BUNDLE = "local.stilltype.studio"
INSTALLED = pathlib.Path("/Applications/OpenCapture.app")
# What the app was called before 1.20.0.
FORMER = "OpenSpeech.app"
# Where Scripts/install.py leaves a version for the open app. See Sources/Studio/Updates.swift.
UPDATE = pathlib.Path.home()/"Library/Application Support/Stilltype/Update"
LSREGISTER = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
BUILDERS = re.compile(r"(^|/)(swift-build|swift-test|swift-package|swift-frontend|swiftc|swiftpm-testing-helper|xctest)( |$)|build-app\.py")

def output(*args):
    return subprocess.run([str(v) for v in args],capture_output=True,text=True,errors="replace").stdout

def info(app):
    try: return plistlib.loads((app/"Contents/Info.plist").read_bytes())
    except (OSError,plistlib.InvalidFileException): return {}

def version(app): return info(app).get("CFBundleShortVersionString","")

def newer(one,other):
    return [int(v) for v in re.findall(r"\d+",one)]>[int(v) for v in re.findall(r"\d+",other)]

def running(pid):
    try: os.kill(int(pid),0)
    except (ValueError,ProcessLookupError): return False
    except PermissionError: pass
    return True

def leftovers(update,installed):
    """What an install left in the update folder. Never a newer version that waits there."""
    waiting, unusable = update/"OpenCapture.app", update/FORMER
    found = [v for v in update.glob(".arriving-*") if not running(v.name.split("-")[1])]
    if waiting.exists() and version(waiting) and not newer(version(waiting),version(installed)): found.append(waiting)
    if unusable.exists(): found.append(unusable)
    return found

def targets(repo,applications,temporary,commands):
    """Everything to delete. `commands` is the running command lines, used to
    keep the socket folder of an app that is still open."""
    found = [repo/".build",repo/".cache/build"]
    for folder in [repo/"dist",repo/".cache"]:
        for app in [*folder.glob("*.app"),*folder.glob("*/*.app")]:
            # A folder that held only the copy goes with it. Anything else stays.
            alone = app.parent!=folder and [v.name for v in app.parent.iterdir() if v.name!=".DS_Store"]==[app.name]
            found.append(app.parent if alone else app)
    for name in ["OpenCapture","OpenSpeech"]: found += applications.glob(f"{name} before *.zip")
    found += [v for name in ["opencapture","openspeech"] for v in temporary.glob(f"{name}-*-*-*-*-*") if v.is_dir() and v.name not in commands]
    return sorted({v for v in found if v.exists() and not v.is_symlink()})

def registered():
    """Every path macOS still lists as this app, including deleted ones."""
    paths, path = set(), None
    for line in output(LSREGISTER,"-dump").splitlines():
        if line.startswith("-----"): path = None
        elif line.startswith("path:"): path = re.sub(r" \(0x[0-9a-f]+\)$","",line[5:].strip())
        elif path and line.startswith("identifier:") and line.split()[1]==BUNDLE: paths.add(pathlib.Path(path))
    return paths-{INSTALLED}

def size(path):
    return int((output("du","-sk",path) or "0").split()[0])/1024/1024

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--dry-run",action="store_true",help="List what would go and change nothing.")
    dry = p.parse_args().dry_run
    repo = pathlib.Path(__file__).resolve().parents[1]
    if subprocess.run(["codesign","--verify","--strict",str(INSTALLED)],capture_output=True).returncode:
        sys.exit(f"{INSTALLED} is missing or damaged. Install a working build first: a copy here may be the only good one.")
    commands = output("ps","-axww","-o","command=")
    if not dry and any(BUILDERS.search(line) and str(repo) in line for line in commands.splitlines()):
        sys.exit("A build or test is running in this folder. Run this again when it is done.")
    found, total = targets(repo,pathlib.Path.home()/"Applications",pathlib.Path("/private/tmp"),commands)+leftovers(UPDATE,INSTALLED), 0
    for path in found:
        gb = size(path); total += gb
        print(f"{'Would remove' if dry else 'Removing'} {gb:6.2f} GB  {path}")
        if dry: continue
        if any(line.startswith(f"{path}/") for line in commands.splitlines()):
            sys.exit(f"Something is running from {path}. Quit it, then run this again.")
        shutil.rmtree(path) if path.is_dir() else path.unlink()
    for path, why in [(UPDATE/"OpenCapture.app","waits for a restart of OpenCapture"),*[(UPDATE/"Old"/name,"goes when the new version has started well") for name in ["OpenCapture.app",FORMER]]]:
        if path.exists() and path not in found: print(f"Keeping {version(path)}, which {why}: {path}")
    others = {v for v in registered() if UPDATE not in v.parents or not v.exists()}
    for path in sorted(others):
        if path.exists():
            real = path.resolve()
            if real not in found and not any(v in real.parents for v in found): print(f"Another copy, not from this folder: {path}")
        elif not dry: output(LSREGISTER,"-u",path)
    print(f"{'Would free' if dry else 'Freed'} {total:.1f} GB. Installed app: {INSTALLED}")

if __name__=="__main__": main()
