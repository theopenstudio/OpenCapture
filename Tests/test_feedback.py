import datetime, json, pathlib, subprocess, sys, tempfile, unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1]/"Scripts/feedback.py"

class FeedbackTests(unittest.TestCase):
    def run_script(self,library,*options):
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder)/"Library.json"
            path.write_text(json.dumps(library))
            return subprocess.run([sys.executable,str(SCRIPT),"--library",str(path),*options],capture_output=True,text=True,check=True).stdout

    def test_prints_notes_and_never_dictations(self):
        now = (datetime.datetime.now(datetime.timezone.utc)-datetime.datetime(2001,1,1,tzinfo=datetime.timezone.utc)).total_seconds()
        def note(text,age): return {"id":text,"date":now-age*86400,"category":"Idea","text":text,"version":"1.11.0"}
        library = {"entries":[{"raw":"private words","clean":"private words"}],"feedback":[note("older",9),note("newest",0)]}
        text = self.run_script(library)
        self.assertLess(text.index("newest"),text.index("older"))
        self.assertNotIn("private",text)
        recent = self.run_script(library,"--json","--days","7")
        self.assertEqual([v["text"] for v in json.loads(recent)],["newest"])
        self.assertNotIn("private",recent)

    def test_no_notes(self):
        self.assertIn("No feedback notes",self.run_script({"entries":[]}))

if __name__=="__main__": unittest.main()
