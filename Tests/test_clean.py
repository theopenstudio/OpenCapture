"""Run with: python3 -m unittest discover Tests"""
import pathlib, sys, tempfile, unittest
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/"Scripts"))
import clean

OPEN = "opencapture-2340B250-05E4-4FAF-9326-16FE895AB9D1"
CLOSED = "opencapture-3D9FA71D-3BD2-4CF4-B3E7-CA4CBC82835A"

class CleanTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name).resolve()
        self.repo, self.apps, self.tmp = self.root/"repo", self.root/"Applications", self.root/"tmp"
        for v in [self.repo,self.apps,self.tmp]: v.mkdir()

    def add(self,path,folder=False):
        path.parent.mkdir(parents=True,exist_ok=True)
        path.mkdir() if folder else path.write_text("x")
        return path

    def found(self,commands=""):
        return clean.targets(self.repo,self.apps,self.tmp,commands)

    def test_removes_every_copy_and_build_output(self):
        self.add(self.repo/"dist/backup-1.9.0/OpenCapture.app",True)
        self.add(self.repo/".cache/test/OpenCapture.app",True)
        expected = [self.repo/"dist/backup-1.9.0",self.repo/".cache/test",
            self.add(self.repo/"dist/OpenCapture.app",True),self.add(self.repo/".build",True),
            self.add(self.repo/".cache/build",True),self.add(self.apps/"OpenCapture before 1.21.0 (2026-12-30).zip"),
            self.add(self.apps/"OpenSpeech before 1.8.3 (2026-12-27).zip")]
        self.assertEqual(self.found(),sorted(expected))

    def test_keeps_downloads_history_and_other_apps(self):
        for v in [".cache/models/model.gguf",".cache/runtime/llama.tgz","dist/Library-before-1.9.1.json"]: self.add(self.repo/v)
        self.add(self.apps/"OpenCam before 2.0 (2026-12-25).zip")
        self.add(self.apps/"OpenCapture.app",True)
        self.assertEqual(self.found(),[])

    def test_keeps_other_files_beside_a_copy(self):
        app = self.add(self.repo/"dist/backup-1.9.0/OpenCapture.app",True)
        self.add(self.repo/"dist/backup-1.9.0/Library.json")
        self.assertEqual(self.found(),[app])

    def test_keeps_the_socket_of_the_open_app(self):
        self.add(self.tmp/OPEN,True)
        closed = self.add(self.tmp/CLOSED,True)
        self.assertEqual(self.found(f"llama-server --host /tmp/{OPEN}/model.sock"),[closed])

    def test_ignores_links(self):
        self.add(self.root/"elsewhere",True)
        (self.repo/".build").symlink_to(self.root/"elsewhere")
        self.assertEqual(self.found(),[])

    def test_notices_a_running_build(self):
        self.assertTrue(clean.BUILDERS.search("/usr/bin/swift-build -c release --scratch-path /x/.cache/build"))
        self.assertTrue(clean.BUILDERS.search("python3 Scripts/build-app.py --cache /x"))
        self.assertFalse(clean.BUILDERS.search("/Applications/OpenCapture.app/Contents/MacOS/OpenCapture"))

if __name__=="__main__": unittest.main()
