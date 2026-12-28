#!/usr/bin/env python3
"""Print the feedback notes saved in OpenCapture on this Mac, newest first.

The library file also holds dictations. Nothing from them is printed, and
nothing is changed or sent anywhere.
"""
import argparse, datetime, json, pathlib, sys

LIBRARY = pathlib.Path.home()/"Library/Application Support/Stilltype/Library.json"
# Swift counts seconds from 2001.
START = datetime.datetime(2001,1,1,tzinfo=datetime.timezone.utc)

def notes(library,days=None,now=None):
    now = now or datetime.datetime.now(datetime.timezone.utc)
    found = []
    for note in library.get("feedback") or []:
        date = START+datetime.timedelta(seconds=note["date"])
        if days is None or now-date<=datetime.timedelta(days=days):
            found.append({"id":note["id"],"date":date.isoformat(timespec="seconds"),"version":note["version"],
                          "category":note["category"],"text":note["text"]})
    return sorted(found,key=lambda v:v["date"],reverse=True)

def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--json",action="store_true",help="print data instead of text")
    parser.add_argument("--days",type=float,help="only notes from the last DAYS days")
    parser.add_argument("--library",type=pathlib.Path,default=LIBRARY,help=argparse.SUPPRESS)
    options = parser.parse_args()
    if not options.library.exists(): sys.exit("OpenCapture has no saved library on this Mac.")
    found = notes(json.loads(options.library.read_text()),options.days)
    if options.json: print(json.dumps(found,indent=2,ensure_ascii=False))
    elif not found: print("No feedback notes.")
    else:
        for note in found: print(f"{note['category']} · {note['date']} · {note['version']}\n{note['text']}\n")

if __name__=="__main__": main()
