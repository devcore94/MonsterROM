"""Check the opt-in profile, default isolation, and no-packaging guard."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[2]


class ProfileTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        for path in ("unica/configs", "scripts/internal", "scripts/utils", "target/t2s",
                     "target/o1s", "prebuilts/samsung/m3qxxx", "out/ultra/fw"):
            (self.root / path).mkdir(parents=True, exist_ok=True)
        for path in ("buildenv.sh", "scripts/make_rom.sh", "unica/configs/essi.sh",
                     "unica/configs/m2s.sh"):
            shutil.copyfile(REPO / path, self.root / path)
        (self.root / "unica/configs/version.sh").touch()
        (self.root / "scripts/utils/build_utils.sh").write_text('LOGE() { echo "$*" >&2; }\n')
        (self.root / "prebuilts/samsung/m3qxxx/audit-donor.py").write_text(
            'import sys\nassert sys.argv[1] == "--check-view"\n')
        gen = self.root / "scripts/internal/gen_config_file.sh"
        gen.write_text("""#!/usr/bin/env bash
TARGET_CODENAME="$1"
source "$SRC_DIR/unica/configs/essi.sh" || exit 1
printf 'SOURCE_FIRMWARE="%s"\nTARGET_CODENAME="%s"\n' "$SOURCE_FIRMWARE" "$1" > "$OUT_DIR/config.sh"
""")
        gen.chmod(0o755)
        self.env = {k: v for k, v in os.environ.items() if k != "SRC_DIR"}

    def execute(self, command):
        return subprocess.run(["bash", "-c", command], cwd=self.root, env=self.env,
                              capture_output=True, text=True, check=False)

    def test_ultra_explicit_and_then_default(self):
        for input in ("SM-G996B_AUT", "SM-G990E_THL"):
            d = self.root / "out/fw" / input
            d.mkdir(parents=True)
            (d / ".extracted").write_text("fixture")
        r = self.execute('source buildenv.sh --ultra t2s && '
                         'echo "$MONSTERROM_ULTRA $SOURCE_FIRMWARE $OUT_DIR $TOOLS_DIR" && '
                         'source buildenv.sh t2s && echo "$MONSTERROM_ULTRA $SOURCE_FIRMWARE $OUT_DIR"')
        self.assertEqual(0, r.returncode, r.stderr)
        self.assertIn(f"true SM-S948B/EUX/offline {self.root}/out/ultra {self.root}/out/tools", r.stdout)
        self.assertIn("false SM-S947B/EUX/", r.stdout)
        self.assertTrue((self.root / "out/ultra/fw/SM-G996B_AUT").is_symlink())

    def test_ultra_accepts_fe_subset_without_aliasing_regular_stock(self):
        for name in ("SM-G996B_AUT", "SM-G990E_THL_arm32"):
            inp = self.root / "out/fw" / name
            inp.mkdir(parents=True)
            (inp / ".extracted").write_text("fixture")
        subset = self.root / "out/fw/SM-G990E_THL_arm32"
        (subset / ".native32-subset").write_text("system-native32-v1\n")
        r = self.execute("source buildenv.sh --ultra t2s")
        self.assertEqual(0, r.returncode, r.stderr)
        self.assertEqual(subset, (self.root / "out/ultra/fw/SM-G990E_THL").resolve())
        self.assertFalse((self.root / "out/fw/SM-G990E_THL").exists())

    def test_does_not_download_missing_firmware(self):
        r = self.execute("source buildenv.sh --ultra t2s")
        self.assertNotEqual(0, r.returncode)
        self.assertIn("Missing prepared local SM-G996B_AUT", r.stderr)

    def test_smoke_without_fe_only_calls_work_tree_stage(self):
        fw = self.root / "out/fw/SM-G996B_AUT"
        fw.mkdir(parents=True)
        (fw / ".extracted").write_text("fixture")
        (self.root / "scripts/utils/build_utils.sh").write_text(
            'echo "Smoke must not load full build dependencies" >&2\nreturn 1\n')
        (self.root / "scripts/utils/common_utils.sh").write_text(
            'LOGE() { echo "$*" >&2; }\nLOG() { echo "$*"; }\n')
        stage_script = self.root / "scripts/internal/create_work_dir.sh"
        shutil.copyfile(REPO / "scripts/internal/create_work_dir.sh", stage_script)
        stage_script.chmod(0o755)
        bin_dir = self.root / "out/tools/bin"
        bin_dir.mkdir(parents=True)
        rsync = bin_dir / "rsync"
        rsync.write_text('#!/bin/bash\necho --mkpath\n')
        rsync.chmod(0o755)
        command = ('source buildenv.sh --ultra-smoke t2s && '
                   'export TARGET_FIRMWARE=SM-G996B/AUT/offline && ')
        no_zip = self.execute(command + 'bash scripts/make_rom.sh -z')
        self.assertIn("packaging is not enabled", no_zip.stderr)
        run = self.execute(command + 'bash scripts/make_rom.sh -x')
        self.assertEqual(0, run.returncode, run.stderr)
        self.assertIn("Ultra smoke work tree ready:", run.stdout)
        self.assertTrue((self.root / "out/ultra/smoke/t2s/work_dir/configs").is_dir())
        self.assertFalse((self.root / "out/ultra/smoke/t2s/work_dir/.completed").exists())
        self.assertFalse((self.root / "out/ultra/fw/SM-G990E_THL").exists())
        helper = self.root / "scripts/internal/apply_ultra_smoke_patches.sh"
        helper.write_text('test -d "$WORK_DIR/configs" && echo two-module-only\n')
        selected = self.execute(command + 'bash scripts/make_rom.sh -x --smoke-patches')
        self.assertEqual(0, selected.returncode, selected.stderr)
        self.assertIn("two-module-only", selected.stdout)
        self.assertIn("ULTRA_SMOKE_PATCHES_OK", selected.stdout)
        refused = self.execute(command + 'bash scripts/make_rom.sh -z --smoke-patches')
        self.assertIn("packaging is not enabled", refused.stderr)
        self.assertNotIn("two-module-only", refused.stdout)
        regular = self.execute('MONSTERROM_ULTRA=false SRC_DIR="$PWD" bash scripts/make_rom.sh -x')
        self.assertNotEqual(0, regular.returncode)
        self.assertIn("Smoke must not load full build dependencies", regular.stderr)
        regular = self.execute("source buildenv.sh --ultra t2s")
        self.assertIn("Missing prepared local SM-G990E_THL", regular.stderr)

    def test_merged_system_ext_preserves_blank_path_root_metadata(self):
        fw = self.root / "out/ultra/fw/SM-S948B_EUX"
        for path in ("system/system", "system_ext/etc"):
            (fw / path).mkdir(parents=True)
        for part in ("system", "system_ext"):
            (fw / f"fs_config-{part}").write_text(" 123 456 751 capabilities=0x40\n")
            (fw / f"file_context-{part}").write_text(
                f"/{part} u:object_r:system_file:s0\n")
        with (fw / "fs_config-system_ext").open("a") as out:
            out.write("system_ext/etc 0 0 755 capabilities=0x0\n")
        (self.root / "scripts/utils/common_utils.sh").write_text('''LOG() { :; }
LOG_STEP_IN() { :; }
LOG_STEP_OUT() { :; }
SET_PROP() { :; }
SET_METADATA() { :; }
DELETE_FROM_WORK_DIR() { :; }
EVAL() { eval "$1"; }
rsync() { cp -a -- "${@: -2:1}" "${@: -1}"; }
ADD_TO_WORK_DIR() {
    grep -Fxq 'system/system_ext 123 456 751 capabilities=0x40' "$WORK_DIR/configs/fs_config-system"
}
''')
        stage = self.root / "scripts/internal/create_work_dir.sh"
        shutil.copyfile(REPO / "scripts/internal/create_work_dir.sh", stage)
        result = self.execute('''
            export SRC_DIR="$PWD" MONSTERROM_ULTRA=true MONSTERROM_ULTRA_SMOKE=true
            export FW_DIR="$PWD/out/ultra/fw" WORK_DIR="$PWD/work"
            export SOURCE_FIRMWARE=SM-S948B/EUX/offline TARGET_FIRMWARE=SM-G996B/AUT/offline
            export TARGET_OS_BUILD_SYSTEM_EXT_PARTITION=false
            bash scripts/internal/create_work_dir.sh
        ''')
        self.assertEqual(0, result.returncode, result.stderr)
        fs = (self.root / "work/configs/fs_config-system").read_text().splitlines()
        self.assertEqual(fs, [" 123 456 751 capabilities=0x40",
                              "system/system_ext 123 456 751 capabilities=0x40",
                              "system/system_ext/etc 0 0 755 capabilities=0x0"])

    def test_ultra_rejects_other_targets(self):
        r = self.execute("source buildenv.sh --ultra o1s")
        self.assertNotEqual(0, r.returncode)
        self.assertIn("only available", r.stderr)

    def test_ultra_selects_only_changed_runtime(self):
        module = REPO / "platform/exynos2100/patches/_native32/customize.sh"
        command = f"""
            TARGET_CODENAME=t2s
            FW_DIR="$PWD/out/ultra/fw"
            WORK_DIR="$PWD/work"
            GET_PROP() {{ echo G990EXXSOHZH4; }}
            ADD_TO_WORK_DIR() {{
                if [[ "$3" == *.apex ]]; then printf '%s %s\n' "$1" "$3"; fi
            }}
            ABORT() {{ exit 1; }}
            source '{module}'
        """
        ultra = self.execute("MONSTERROM_ULTRA=true; " + command)
        old = self.execute("MONSTERROM_ULTRA=false; " + command)
        self.assertEqual(0, ultra.returncode, ultra.stderr)
        self.assertEqual(0, old.returncode, old.stderr)
        self.assertIn("SM-S948B_EUX/.runtime system/apex/com.android.runtime.apex", ultra.stdout)
        self.assertIn("m2sxxx system/apex/com.android.i18n.apex", ultra.stdout)
        self.assertIn("m2sxxx system/apex/com.android.runtime.apex", old.stdout)

    def test_rejects_packaging_before_work_tree_or_download(self):
        r = self.execute('export SRC_DIR="$PWD" OUT_DIR="$PWD/out/ultra" MONSTERROM_ULTRA=true '
                         'TARGET_CODENAME=t2s SOURCE_FIRMWARE=SM-S948B/EUX/offline '
                         'TARGET_FIRMWARE=SM-G996B/AUT/offline; bash scripts/make_rom.sh -z')
        self.assertNotEqual(0, r.returncode)
        self.assertIn("packaging is not enabled", r.stderr)


if __name__ == "__main__":
    unittest.main()
