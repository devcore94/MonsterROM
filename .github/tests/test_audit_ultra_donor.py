"""Audit must not accept a mismatched receipt or generic host labels."""
import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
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

    def test_stage_view_links_payload_and_copies_native_metadata_only(self):
        spec = importlib.util.spec_from_file_location("audit_donor", HERE)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        native = self.metadata / "file_context-system"
        original = self.donor / "file_context-system"
        original.write_text("/ u:object_r:fuse:s0\n")
        runtime = self.top / "dev.apex"
        runtime.write_bytes(b"fixture")
        pinned = hashlib.sha256(runtime.read_bytes()).hexdigest()
        out = self.top / "ultra/fw/SM-S948B_EUX"
        with patch.object(module, "DEV_ULTRA_RUNTIME", pinned):
            module.stage_view(self.donor, self.metadata, runtime, out, "a" * 64)
            with self.assertRaisesRegex(ValueError, "unused output directory"):
                module.stage_view(self.donor, self.metadata, runtime, out, "a" * 64)
        self.assertTrue((out / "system").is_symlink())
        self.assertEqual(self.donor / "system", (out / "system").resolve())
        self.assertEqual(native.read_bytes(), (out / native.name).read_bytes())
        self.assertIn("fuse:s0", original.read_text())
        self.assertEqual(runtime.read_bytes(),
                         (out / ".runtime/system/system/apex/com.android.runtime.apex").read_bytes())
        receipt = json.loads((out / ".monsterrom-ultra-inputs.json").read_text())
        self.assertEqual(pinned, receipt["runtime_sha256"])
        self.assertEqual(10, len(receipt["manifests_sha256"]))
        stock = self.donor / "system/system/apex"
        runtime_pin = hashlib.sha256((stock / "com.android.runtime.apex").read_bytes()).hexdigest()
        i18n_pin = hashlib.sha256((stock / "com.android.i18n.apex").read_bytes()).hexdigest()
        with patch.object(module, "DEV_ULTRA_RUNTIME", pinned), \
             patch.object(module, "STOCK_ULTRA_RUNTIME", runtime_pin), \
             patch.dict(module.STOCK_M2S, {"com.android.i18n": i18n_pin}):
            module.check_prepared_view(out)
            (out / native.name).write_text("/ u:object_r:system_file:s0\n")
            with self.assertRaisesRegex(ValueError, "manifest digests"):
                module.check_prepared_view(out)

    def test_stage_refuses_wrong_runtime_without_writing(self):
        spec = importlib.util.spec_from_file_location("audit_donor", HERE)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        runtime = self.top / "wrong.apex"
        runtime.write_bytes(b"wrong")
        with self.assertRaisesRegex(ValueError, "Wrong Ultra development runtime"):
            module.stage_view(self.donor, self.metadata, runtime,
                              self.top / "ultra/fw/SM-S948B_EUX", "a" * 64)
        self.assertFalse((self.top / "ultra").exists())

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
