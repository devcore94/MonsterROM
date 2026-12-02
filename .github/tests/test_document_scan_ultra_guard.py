# SPDX-License-Identifier: GPL-3.0-or-later
import contextlib
import hashlib
import importlib.util
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


DIR = Path(__file__).resolve().parents[2] / "target/t2s/patches/document_scan"
GEN = DIR / "source/patch_release_stores.py"
SPEC = importlib.util.spec_from_file_location("document_scan", GEN)
SCAN = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SCAN)


class DocumentScanGuardTests(unittest.TestCase):
    def test_verify_only_accepts_matching_hash_and_rejects_changes(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "scanner.so"
            path.write_bytes(b"fixture")
            fingerprints = {path.name: (hashlib.sha256(b"fixture").hexdigest(), ())}
            with patch.object(SCAN, "CAMERA_LIBRARIES", fingerprints), \
                 patch.object(sys, "argv", [str(GEN), "--verify-only", temp]):
                SCAN.main()
                self.assertEqual(list(Path(temp).iterdir()), [path])
                path.write_bytes(b"changed")
                err = io.StringIO()
                with contextlib.redirect_stderr(err), self.assertRaises(SystemExit) as failure:
                    SCAN.main()
                self.assertEqual(failure.exception.code, 1)
                self.assertIn("Unexpected document-scan SHA-256", err.getvalue())

    def test_ultra_unknown_revision_stops_before_overlay(self):
        with tempfile.TemporaryDirectory() as temp:
            libdir = Path(temp) / "system/system/lib64"
            libdir.mkdir(parents=True)
            (libdir / "libSmartScan.camera.samsung.so").write_bytes(b"changed")
            shell = '''
                MODPATH=$1 WORK_DIR=$2 MONSTERROM_ULTRA=$3
                ADD_TO_WORK_DIR() { echo "staged $3"; }
                ABORT() { echo "$*" >&2; exit 42; }
                source "$MODPATH/customize.sh"
            '''
            for ultra in ("true", "false"):
                r = subprocess.run(["bash", "-c", shell, "test", str(DIR), temp, ultra],
                                   capture_output=True, text=True)
                if ultra == "true":
                    self.assertEqual(r.returncode, 42, r.stderr)
                    self.assertIn("Unexpected Ultra document-scan inputs", r.stderr)
                    self.assertNotIn("staged", r.stdout)
                else:
                    self.assertEqual(r.returncode, 0, r.stderr)
                    self.assertEqual(r.stdout.count("staged"), 2)
