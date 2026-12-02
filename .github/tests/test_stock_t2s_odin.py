# SPDX-License-Identifier: GPL-3.0-or-later
import io
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import unittest
import zipfile

HERE = Path(__file__).resolve().parents[2] / "prebuilts/samsung/m3qxxx"
AP = "AP_G996BXXSJHZC2_G996BXXSJHZC2_REV00_user_low_ship.tar.md5"


class StockT2sTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.directory = Path(tmp.name)
        self.archive = self.directory / "fixture.zip"

    def write_zip(self, members, ap=AP, duplicate=False):
        data = io.BytesIO()
        with tarfile.open(fileobj=data, mode="w") as tar:
            for name, value in members:
                item = tarfile.TarInfo(name)
                item.size = len(value)
                tar.addfile(item, io.BytesIO(value))
        with zipfile.ZipFile(self.archive, "w", zipfile.ZIP_DEFLATED) as archive:
            archive.writestr(ap, data.getvalue() + b"Odin trailer")
            if duplicate:
                archive.writestr("other/" + ap, data.getvalue())

    def run_inspect(self):
        return subprocess.run(["bash", HERE / "import-stock-t2s.sh", "--inspect",
                               self.archive], capture_output=True, text=True)

    def extract(self):
        return subprocess.run(["python3", HERE / "stock_odin.py", self.archive,
                               "--extract-to", self.directory], capture_output=True, text=True)

    def test_inventory_and_raw_ap(self):
        self.write_zip([("./super.img", b"raw super"), ("boot.img", b"ANDROID!boot"),
                        ("userdata.img", b"ignore")])
        self.assertIn(AP, self.run_inspect().stdout)
        run = self.extract()
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual((self.directory / "super.img").read_bytes(), b"raw super")
        self.assertFalse((self.directory / "userdata.img").exists())

    @unittest.skipUnless(shutil.which("lz4"), "requires lz4")
    def test_stream_lz4(self):
        lz4 = subprocess.run(["lz4", "-c"], input=b"sparse super", capture_output=True,
                             check=True).stdout
        self.write_zip([("super.img.lz4", lz4), ("boot.img", b"ANDROID!boot")])
        run = self.extract()
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual((self.directory / "super.img").read_bytes(), b"sparse super")

    def test_wrong_ap_or_duplicate(self):
        self.write_zip([], ap=AP.replace("G996BXXSJHZC2", "S948BXXU6ZZKU"))
        self.assertIn("Wrong or invalid AP", self.run_inspect().stderr)
        self.write_zip([], duplicate=True)
        self.assertIn("exactly one AP", self.run_inspect().stderr)

    def test_missing_duplicate_or_invalid_inner_image(self):
        for entries, error in [
            ([("boot.img", b"ANDROID!boot")], "Missing AP images"),
            ([("super.img", b"super"), ("./super.img", b"super")], "duplicate AP image"),
            ([("super.img", b"super"), ("boot.img", b"not boot")], "Invalid Android boot"),
        ]:
            with self.subTest(error=error):
                for name in ("boot.img", "super.img"):
                    (self.directory / name).unlink(missing_ok=True)
                self.write_zip(entries)
                self.assertIn(error, self.extract().stderr)

    def test_fe_ap_ignores_boot_and_accepts_direct_system(self):
        ap = "AP_G990EXXSOHZH4_G990EXXSOHZH4_REV01_user_low_ship.tar.md5"
        self.write_zip([("boot.img", b"ignored"), ("system.img", b"direct system")], ap=ap)
        run = subprocess.run(["bash", HERE / "import-stock-t2s.sh", "--fe-arm32", "--inspect",
                              self.archive], capture_output=True, text=True)
        self.assertIn(ap, run.stdout)
        run = subprocess.run(["python3", HERE / "stock_odin.py", "--fe-arm32", self.archive,
                              "--extract-to", self.directory], capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual((self.directory / "system.img").read_bytes(), b"direct system")
        self.assertFalse((self.directory / "boot.img").exists())
