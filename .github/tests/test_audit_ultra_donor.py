"""Audit must not accept a mismatched receipt or generic host labels."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile


HERE = Path(__file__).resolve().parents[2] / "prebuilts/samsung/m3qxxx/audit-donor.py"
PARTITIONS = ("system", "system_ext", "product", "vendor", "odm")


class AuditTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.top = Path(temp.name)
        self.donor = self.top / "SM-S948B_EUX"
        self.metadata = self.top / "SM-S948B_EUX_native_metadata"
        for root in (self.donor, self.metadata):
            root.mkdir()
            (root / ".extracted").write_text("S948BXXU6ZZKU")
            (root / ".odin-zip.sha256").write_text("a" * 64 + "\n")
        for part in PARTITIONS:
            (self.donor / part).mkdir()
            (self.metadata / f"fs_config-{part}").write_text(" 0 0 755 capabilities=0x0\n")
            (self.metadata / f"file_context-{part}").write_text(f"/{part} u:object_r:system_file:s0\n")
        apex = self.donor / "system/system/apex"
        apex.mkdir(parents=True)
        for module in ("com.android.runtime", "com.android.i18n"):
            with zipfile.ZipFile(apex / f"{module}.apex", "w") as archive:
                for name in ("apex_manifest.pb", "apex_pubkey", "apex_payload.img"):
                    archive.writestr(name, f"{module}/{name}")

    def audit(self):
        return subprocess.run([sys.executable, HERE, "--fw-dir", self.top],
                              capture_output=True, text=True, check=False)

    def test_valid_sidecar_and_apex_report(self):
        r = self.audit()
        self.assertEqual(0, r.returncode, r.stderr)
        self.assertIn("product: 1 rows, 1 SELinux labels", r.stdout)
        self.assertIn("apex_payload.img:", r.stdout)

    def test_mismatched_pin_fails(self):
        (self.metadata / ".odin-zip.sha256").write_text("b" * 64)
        r = self.audit()
        self.assertNotEqual(0, r.returncode)
        self.assertIn("different Odin ZIPs", r.stderr)

    def test_accepts_samsung_hyphenated_vendor_type(self):
        (self.metadata / "file_context-vendor").write_text(
            "/vendor/bin/diag-router u:object_r:vendor_diag-router_exec:s0\n")
        r = self.audit()
        self.assertEqual(0, r.returncode, r.stderr)
        self.assertIn("vendor_diag-router_exec", r.stdout)

    def test_generic_host_metadata_fails(self):
        (self.metadata / "file_context-system").write_text("/system u:object_r:fuse:s0\n")
        r = self.audit()
        self.assertNotEqual(0, r.returncode)
        self.assertIn("Invalid or duplicate system label", r.stderr)

    def test_missing_manifest_entry_fails(self):
        (self.metadata / "fs_config-system").write_text("")
        r = self.audit()
        self.assertNotEqual(0, r.returncode)
        self.assertIn("Mismatched system manifest counts", r.stderr)


if __name__ == "__main__":
    unittest.main()
