# SPDX-License-Identifier: GPL-3.0-or-later
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[2]
SCRIPT = "prebuilts/samsung/m3qxxx/check-smoke-erofs.sh"


class MetadataImageTests(unittest.TestCase):
    def test_selects_metadata_tool_and_creates_only_unsigned_scratch_images(self):
        with tempfile.TemporaryDirectory() as temp:
            top = Path(temp)
            (top / SCRIPT).parent.mkdir(parents=True)
            shutil.copyfile(REPO / SCRIPT, top / SCRIPT)
            work = top / "out/ultra/smoke/t2s/work_dir"
            (work / "configs").mkdir(parents=True)
            for part in ("system", "product", "vendor", "odm"):
                (work / part).mkdir()
                for kind in ("file_context", "fs_config"):
                    (work / "configs" / f"{kind}-{part}").write_text("fixture\n")
            merged = work / "system/system/system_ext"
            merged.mkdir(parents=True)
            (work / "configs/fs_config-system").write_text("system/system_ext 0 0 755\n")

            tool = top / "mkfs.erofs"
            tool.write_text("""#!/usr/bin/env bash
set -e
if [ "$1" = --help ]; then
    echo '--mount-point --fs-config-file --file-contexts lz4hc'
    exit 0
fi
printf '%s\t' "$@" >> "$TRACE"
echo >> "$TRACE"
truncate -s 4096 "${@: -2:1}"
""")
            tool.chmod(0o755)
            free = top / "df"
            free.write_text("#!/usr/bin/env bash\necho 'disk 50000000 0 50000000 0% /'\n")
            free.chmod(0o755)
            trace = top / "calls"
            env = {**os.environ, "PATH": f"{top}:{os.environ['PATH']}",
                   "TRACE": str(trace), "MKFS_EROFS": str(tool)}
            r = subprocess.run(["bash", top / SCRIPT], env=env, capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn("EROFS_METADATA_TOTAL: 16384 bytes", r.stdout)
            self.assertFalse(list(work.parent.glob(".erofs-metadata.*")))
            lines = trace.read_text().splitlines()
            self.assertEqual(len(lines), 4)
            self.assertIn("--mount-point\t/\t", lines[0])
            self.assertIn("/configs/fs_config-system\t", lines[0])
            self.assertIn("/configs/file_context-system\t", lines[0])
            self.assertIn("--mount-point\tproduct\t", lines[1])
            (work / "configs/fs_config-system").write_text("fixture\n")
            stale = subprocess.run(["bash", top / SCRIPT], env=env,
                                   capture_output=True, text=True)
            self.assertNotEqual(stale.returncode, 0)
            self.assertIn("system_ext root metadata", stale.stderr)
