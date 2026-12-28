"""Run with: python3 -m unittest discover Tests"""
import os, pathlib, plistlib, shutil, subprocess, sys, tempfile, unittest
from unittest import mock
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/"Scripts"))
import clean, install

class InstallTests(unittest.TestCase):
    """Made-up apps of a few kilobytes in a temporary folder. Nothing is opened."""
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name).resolve()
        self.installed, self.update = self.root/"Applications/OpenCapture.app", self.root/"Support/Update"
        self.waiting, self.old = self.update/"OpenCapture.app", self.update/"Old/OpenCapture.app"
        self.installed.parent.mkdir()
        since = mock.patch.object(install,"SINCE","1.0.0")
        since.start()
        self.addCleanup(since.stop)

    def make(self,path,version,bundle=clean.BUNDLE,signer="one"):
        (path/"Contents/MacOS").mkdir(parents=True)
        shutil.copy("/usr/bin/true",path/"Contents/MacOS"/path.stem)
        (path/"Contents/Info.plist").write_bytes(plistlib.dumps(dict(CFBundleIdentifier=bundle,
            CFBundleShortVersionString=version,CFBundleExecutable=path.stem,CFBundlePackageType="APPL")))
        # Stands in for a certificate: the app is known by this name instead of by its hash.
        rule = ["-i",signer,f'-r=designated => identifier "{signer}"'] if signer else []
        subprocess.run(["codesign","--force","-s","-",*rule,str(path)],check=True,capture_output=True)
        return path

    def built(self,version,**more): return self.make(self.root/f"built-{version}/OpenCapture.app",version,**more)

    def run_install(self,app,*opened):
        """`opened` is whether OpenCapture is open, each time that is asked."""
        answers = list(opened)
        return install.install(app,self.installed,self.update,lambda _: answers.pop(0) if len(answers)>1 else answers[0])

    def versions(self): return tuple(clean.version(v) for v in [self.installed,self.waiting,self.old])

    def refused(self,app,*opened):
        before = self.versions()
        with self.assertRaises(SystemExit) as stop: self.run_install(app,*opened)
        self.assertEqual(self.versions(),before)
        self.assertEqual(list(self.update.glob(".arriving-*")),[])
        return str(stop.exception)

    def test_closed_installs_at_once_and_keeps_the_old_one(self):
        self.make(self.installed,"1.9.0")
        self.assertIn("is installed",self.run_install(self.built("1.10.0"),False))
        self.assertEqual(self.versions(),("1.10.0","","1.9.0"))
        self.assertTrue(install.verify(self.installed) and install.verify(self.old))
        # Again, also with a version that is not higher.
        self.run_install(self.built("1.9.5"),False)
        self.assertEqual(self.versions(),("1.9.5","","1.10.0"))

    def test_installs_where_there_was_none(self):
        self.run_install(self.built("1.10.0"),False)
        self.assertEqual(self.versions(),("1.10.0","",""))

    def test_open_waits_and_leaves_the_app_alone(self):
        self.make(self.installed,"1.9.0")
        self.assertIn("waits in",self.run_install(self.built("1.10.0"),True))
        self.assertEqual(self.versions(),("1.9.0","1.10.0",""))
        self.assertTrue(install.verify(self.waiting))
        self.run_install(self.built("1.11.0"),True)
        self.assertEqual(self.versions(),("1.9.0","1.11.0",""))
        self.assertIn("already waiting",self.refused(self.built("1.10.5"),True))
        self.assertEqual([v.name for v in self.update.iterdir()],["OpenCapture.app"])

    def test_open_needs_a_higher_version(self):
        self.make(self.installed,"1.9.0")
        for v in ["1.9.0","1.8.9"]: self.assertIn("Raise the version",self.refused(self.built(v),True))

    def test_a_version_without_the_button_has_to_be_closed(self):
        self.make(self.installed,"1.9.0")
        with mock.patch.object(install,"SINCE","1.9.1"): self.assertIn("Quit it",self.refused(self.built("1.10.0"),True))

    def test_quit_while_copying_installs_at_once(self):
        self.make(self.installed,"1.9.0")
        self.run_install(self.built("1.10.0"),True,False)
        self.assertEqual(self.versions(),("1.10.0","","1.9.0"))

    def test_refuses_damaged_foreign_and_differently_signed_apps(self):
        self.make(self.installed,"1.9.0")
        damaged = self.built("1.10.0")
        (damaged/"Contents/MacOS/OpenCapture").write_text("half")
        for opened in [True,False]:
            self.assertIn("not a whole",self.refused(damaged,opened))
        self.assertIn("not a whole",self.refused(self.built("1.11.0",bundle="other.app"),False))
        self.assertIn("signed by someone else",self.refused(self.built("1.12.0",signer="two"),False))

    def test_an_app_without_identity_takes_any_whole_build(self):
        self.make(self.installed,"1.9.0",signer=None)
        self.run_install(self.built("1.10.0"),True)
        self.assertEqual(self.versions(),("1.9.0","1.10.0",""))

    def test_a_refused_move_changes_nothing(self):
        self.make(self.installed,"1.9.0")
        with mock.patch.object(install,"swap",side_effect=OSError("refused")), self.assertRaises(OSError):
            self.run_install(self.built("1.10.0"),False)
        self.assertEqual(clean.version(self.installed),"1.9.0")
        self.assertTrue(install.verify(self.installed))
        with self.assertRaises(OSError): install.swap(self.root/"nothing",self.installed)
        self.assertEqual(clean.version(self.installed),"1.9.0")

    def test_takes_over_from_the_app_under_its_former_name(self):
        former = self.make(self.installed.with_name("OpenSpeech.app"),"1.9.0")
        self.make(self.update/"OpenSpeech.app","1.9.5")
        self.assertIn("new name",self.refused(self.built("1.10.0"),True))
        self.assertEqual(clean.version(former),"1.9.0")
        self.assertIn("signed by someone else",self.refused(self.built("1.11.0",signer="two"),False))
        self.assertIn("is installed",self.run_install(self.root/"built-1.10.0/OpenCapture.app",False))
        self.assertFalse(former.exists() or (self.update/"OpenSpeech.app").exists())
        self.assertEqual(clean.version(self.installed),"1.10.0")
        self.assertEqual(clean.version(self.update/"Old/OpenSpeech.app"),"1.9.0")
        self.assertTrue(install.verify(self.installed) and install.verify(self.update/"Old/OpenSpeech.app"))
        # From here on it is an ordinary update again.
        self.run_install(self.built("1.12.0"),False)
        self.assertEqual(self.versions(),("1.12.0","","1.10.0"))

    def test_knows_whether_the_app_is_open(self):
        lines = f"/bin/zsh\n{self.installed}/Contents/MacOS/OpenCapture --setup\n"
        with mock.patch.object(install,"output",return_value=lines):
            self.assertTrue(install.is_open(self.installed))
            self.assertFalse(install.is_open(self.waiting))

    def test_clean_keeps_a_waiting_update(self):
        self.make(self.installed,"1.9.0")
        self.make(self.waiting,"1.10.0")
        self.make(self.old,"1.8.0")
        now, gone = self.update/f".arriving-{os.getpid()}", self.update/".arriving-99999999"
        for v in [now,gone]: v.mkdir()
        self.assertEqual(clean.leftovers(self.update,self.installed),[gone])
        shutil.rmtree(self.waiting)
        self.make(self.waiting,"1.9.0")
        self.assertEqual(clean.leftovers(self.update,self.installed),[gone,self.waiting])

if __name__=="__main__": unittest.main()
