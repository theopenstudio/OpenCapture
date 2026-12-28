#!/usr/bin/env python3
"""Build OpenCapture and install it in /Applications.

Closed: installed at once. Open: the finished app waits in the update folder, and
OpenCapture offers "Update ready, restart". Nothing is quit, and no permission is
lost. The version before stays in the update folder until the new one has
started well. OpenCapture then removes it.

The app was called OpenSpeech before 1.20.0. That one has to be closed, once: it
cannot change its own name. It is kept as the version before, like any other.
"""
import argparse, contextlib, ctypes, os, pathlib, shutil, subprocess, sys
import clean

# The first version that looks in the update folder.
SINCE = "1.19.0"

def output(*args):
    return subprocess.run([str(v) for v in args],capture_output=True,text=True,errors="replace").stdout

def is_open(installed):
    program = f"{installed}/Contents/MacOS/{installed.stem}"
    return any(v==program or v.startswith(program+" ") for v in output("ps","-axww","-o","command=").splitlines())

def signer(app):
    """What macOS knows the app by. None without an identity: then it is only the hash of one build."""
    for line in output("codesign","-d","-r-",app).splitlines():
        if line.startswith("designated => ") and "cdhash" not in line: return line.removeprefix("designated => ")

def verify(app,requirement=None):
    rule = [f"-R={requirement}"] if requirement else []
    return subprocess.run(["codesign","--verify","--strict","--deep",*rule,str(app)],capture_output=True).returncode==0

def swap(one,other):
    """Both change places in one step, so there is never no app, or half of one."""
    if ctypes.CDLL(None,use_errno=True).renamex_np(os.fsencode(one),os.fsencode(other),ctypes.c_uint(2)):
        code = ctypes.get_errno()
        raise OSError(code,os.strerror(code),str(other))

def put(waiting,installed,update):
    """Installs the waiting copy and keeps the one it replaces."""
    if not installed.exists(): return waiting.rename(installed)
    swap(waiting,installed)
    old = update/"Old"
    shutil.rmtree(old,ignore_errors=True)
    old.mkdir()
    waiting.rename(old/"OpenCapture.app")

def take_over(waiting,installed,update,former):
    """The same as put, for the app under its former name. The new one is there before the old one goes."""
    waiting.rename(installed)
    old = update/"Old"
    shutil.rmtree(old,ignore_errors=True)
    old.mkdir()
    former.rename(old/former.name)
    # A version that waited for the former name can never be used now.
    shutil.rmtree(update/former.name,ignore_errors=True)

def install(app,installed=clean.INSTALLED,update=clean.UPDATE,open_now=is_open):
    """Returns what happened. Stops with a message, and changes nothing, when it should not go on."""
    former = installed.with_name(clean.FORMER)
    here = former if former.exists() and not installed.exists() else installed
    waiting, version, now = update/"OpenCapture.app", clean.version(app), clean.version(here)
    if clean.info(app).get("CFBundleIdentifier")!=clean.BUNDLE or not verify(app): sys.exit(f"{app} is not a whole, signed OpenCapture.")
    if now and not verify(app,signer(here)):
        sys.exit("This build is signed by someone else than the installed app, so macOS would ask for every permission again. Nothing was changed.")
    def check():
        if not open_now(here): return False
        if here==former: sys.exit(f"OpenSpeech {now} is open. The app has a new name, so it cannot switch by itself this once. Quit it, then run this again.")
        if clean.newer(SINCE,now): sys.exit(f"OpenCapture {now} is open and cannot switch by itself yet. Quit it, then run this again.")
        if not clean.newer(version,now):
            sys.exit(f"OpenCapture {now} is open and this is {version}. Only a higher version can wait for a restart. Raise the version, or quit OpenCapture first.")
        if clean.newer(clean.version(waiting),version):
            sys.exit(f"OpenCapture {clean.version(waiting)} is already waiting, which is newer than {version}. Nothing was changed.")
        return True
    check()
    update.mkdir(mode=0o700,parents=True,exist_ok=True)
    arriving = update/f".arriving-{os.getpid()}"
    try:
        # The open app only looks at the finished name, so it never sees half a copy.
        arriving.mkdir()
        subprocess.run(["/bin/cp","-cRp",str(app),str(arriving/"OpenCapture.app")],check=True)
        if not verify(arriving/"OpenCapture.app"): sys.exit("The copy is damaged. Nothing was changed.")
        with contextlib.suppress(FileNotFoundError): waiting.rename(arriving/"earlier.app")
        (arriving/"OpenCapture.app").rename(waiting)
    finally: shutil.rmtree(arriving,ignore_errors=True)
    # It may have been quit, or opened, while this was copying.
    if check(): return f"OpenCapture is open. {version} waits in {update} and OpenCapture now offers “Update ready, restart”."
    # Quitting may have installed it already.
    if clean.version(waiting)==version:
        take_over(waiting,installed,update,former) if here==former else put(waiting,installed,update)
    return f"OpenCapture {version} is installed in {installed}. Open it to finish: it then removes the version before."

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--app",type=pathlib.Path,help="Install this finished OpenCapture.app. Default: build it first.")
    p.add_argument("--cache",type=pathlib.Path,help="Models and build output. Default: .cache in this folder.")
    a = p.parse_args()
    repo = pathlib.Path(__file__).resolve().parents[1]
    app = a.app and a.app.resolve()
    if not app:
        app = repo/"dist/OpenCapture.app"
        subprocess.run([sys.executable,str(repo/"Scripts/build-app.py"),"--cache",str(a.cache or repo/".cache"),"--output",str(app)],check=True)
    print(install(app))

if __name__=="__main__": main()
