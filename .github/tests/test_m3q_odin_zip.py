#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Host-only checks for the Ultra donor inventory and streamed AP reader."""
import io
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import unittest
import warnings
import zipfile


HERE = Path(__file__).resolve().parents[2] / "prebuilts/samsung/m3qxxx"
AP = "AP_S948BXXU6ZZKU_MULTI_CERT_meta_OS17.tar.md5"
BL = "BL_S948BXXU6ZZKU_MULTI_CERT.tar.md5"
CP = "CP_S948BXXU6ZZKU_MULTI_CERT.tar.md5"
CSC = "CSC_OXM_S948BOXM6ZZKU_MULTI_CERT.tar.md5"


class OdinZipTest(unittest.TestCase):
    def setUp(self):
        fixture = tempfile.TemporaryDirectory()
        self.addCleanup(fixture.cleanup)
        self.archive = Path(fixture.name) / "fixture.zip"

    def make_zip(self, images=("super.img.lz4",), ap=AP, cp=CP, extra=()):
        payload = io.BytesIO()
        with tarfile.open(fileobj=payload, mode="w") as tar:
            for name in ("boot.img.lz4", *images):
                content = name.encode()
                member = tarfile.TarInfo(name)
                member.size = len(content)
                tar.addfile(member, io.BytesIO(content))
        with warnings.catch_warnings():
            warnings.filterwarnings("ignore", message="Duplicate name:", category=UserWarning)
            with zipfile.ZipFile(self.archive, "w", zipfile.ZIP_DEFLATED) as archive:
                with archive.open(ap, "w", force_zip64=True) as entry:
                    entry.write(payload.getvalue())
                for name in (BL, cp, CSC, *extra):
                    archive.writestr(name, b"example")

    def invoke(self, action):
        return subprocess.run([sys.executable, HERE / "odin_zip.py", action, self.archive],
                              capture_output=True, check=False)

    def test_exact_ultra_package_is_recognized_by_entrypoint(self):
        self.make_zip()
        r = subprocess.run([HERE / "import-odin.sh", "--inspect", self.archive],
                           capture_output=True, check=False)
        self.assertEqual(0, r.returncode, r.stderr)
        self.assertIn(b"SM-S948B S948BXXU6ZZKU", r.stdout)
        self.assertIn(AP.encode(), r.stdout)

    def test_termux_rejects_root_as_export_owner(self):
        r = subprocess.run([HERE / "import-odin.sh", "--termux-native", "0:0", "a" * 64, self.archive],
                           capture_output=True, check=False)
        self.assertNotEqual(0, r.returncode)
        self.assertIn(b"APP_UID:APP_GID", r.stderr)

    def test_rejects_cached_manifests_with_host_labels(self):
        self.make_zip()
        fw = self.archive.parent / "fw"
        donor = fw / "SM-S948B_EUX"
        donor.mkdir(parents=True)
        (donor / ".extracted").write_text("S948BXXU6ZZKU")
        (donor / ".odin-zip.sha256").write_text("a" * 64)
        (donor / "file_context-system").write_text("/ u:object_r:fuse:s0\n")
        r = subprocess.run([HERE / "import-odin.sh", "a" * 64, self.archive],
                           env={**os.environ, "FW_DIR": str(fw)},
                           capture_output=True, check=False)
        self.assertNotEqual(0, r.returncode)
        self.assertIn(b"Android FUSE host labels", r.stderr)
        self.assertTrue(donor.is_dir())

    def test_native_mount_uses_short_partition_path(self):
        image = self.archive.parent / ("long-staging-name-" * 5) / "system_a.img"
        image.parent.mkdir()
        image.touch()
        mount = self.archive.parent / "mount"
        script = (HERE / "import-odin.sh").read_text()
        body = script.split("native_mount()\n", 1)[1].split("\nnative_unmount()", 1)[0]
        body = body.replace("/system/bin/losetup", "fake_loop").replace("/system/bin/mount", "fake_mount")
        shell = ("""
set -eu
fake_loop() {
    [[ "$1" == -fsr && ${#2} -lt 64 && "$2" -ef "$expected_image" ]]
    printf %s /dev/block/loop23
}
fake_mount() {
    [[ "$5" == /dev/block/loop23 && "$6" == "$expected" ]]
}
expected="$2"
expected_image="$1"
NATIVE_TMP=$(dirname "$2")
LOOP_DIR=""
""" + "native_mount()\n" + body + '\nnative_mount "$1" "$2"\n')
        r = subprocess.run(["bash", "-c", shell, "test", image, mount],
                           capture_output=True, check=False)
        self.assertEqual(0, r.returncode, r.stderr)

    def test_streams_only_the_super_image_from_ap(self):
        self.make_zip()
        r = self.invoke("stream-super")
        self.assertEqual(0, r.returncode, r.stderr)
        self.assertEqual(b"super.img.lz4", r.stdout)

    def test_s26_plus_firmware_is_not_accepted(self):
        self.make_zip(ap=AP.replace("S948BXXU6ZZKU", "S947BXXU6ZZKV"))
        r = self.invoke("inspect")
        self.assertNotEqual(0, r.returncode)
        self.assertIn(b"wrong AP image", r.stderr)

    def test_mixed_modem_is_not_accepted(self):
        self.make_zip(cp=CP.replace("S948BXXU6ZZKU", "S947BXXU6ZZKV"))
        r = self.invoke("inspect")
        self.assertNotEqual(0, r.returncode)
        self.assertIn(b"wrong CP image", r.stderr)

    def test_duplicate_ap_and_traversal_are_rejected(self):
        for member in (AP, "../" + AP):
            with self.subTest(member=member):
                self.make_zip(extra=(member,))
                self.assertNotEqual(0, self.invoke("inspect").returncode)

    def test_missing_and_duplicate_super_are_rejected(self):
        for images in ((), ("super.img.lz4", "./super.img.lz4")):
            with self.subTest(images=images):
                self.make_zip(images=images)
                self.assertNotEqual(0, self.invoke("stream-super").returncode)


if __name__ == "__main__":
    unittest.main()
