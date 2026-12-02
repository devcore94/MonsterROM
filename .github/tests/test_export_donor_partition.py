"""Protect Android staging against unsupported permission changes on symlinks."""
import errno
import importlib.util
import os
from pathlib import Path
import stat
import struct
import tempfile
import unittest
from unittest.mock import patch


EXTRACTOR = Path(__file__).resolve().parents[2] / "prebuilts/samsung/m2sxxx/export_partition.py"
SPEC = importlib.util.spec_from_file_location("export_partition", EXTRACTOR)
EXPORT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(EXPORT)


class ExportTest(unittest.TestCase):
    @unittest.skipUnless(hasattr(os, "setxattr"), "host must support xattrs")
    def test_libc_fallback_reads_binary_attributes_without_following_symlinks(self):
        with tempfile.TemporaryDirectory() as temp:
            top = Path(temp)
            direct, link = top / "direct", top / "link"
            direct.touch()
            link.symlink_to(direct)
            data = bytes(range(256)) * 4
            try:
                os.setxattr(direct, "user.fixture", data)
            except OSError as error:
                if error.errno in (errno.ENOTSUP, errno.EPERM):
                    self.skipTest("test filesystem cannot set user xattrs")
                raise
            with patch.object(EXPORT.os, "getxattr", None):
                self.assertEqual(data, EXPORT.read_xattr(direct, "user.fixture"))
                for path, name in ((direct, "user.absent"), (link, "user.fixture")):
                    with self.assertRaises(OSError) as caught:
                        EXPORT.read_xattr(path, name)
                    self.assertEqual(errno.ENODATA, caught.exception.errno)

    def test_rejects_host_fuse_label_before_staging(self):
        with tempfile.TemporaryDirectory() as temp:
            top = Path(temp)
            mount, output = top / "mount", top / "out"
            mount.mkdir()
            output.mkdir()
            with patch.object(EXPORT.os.path, "ismount", return_value=True), \
                 patch.object(EXPORT, "capabilities", return_value=0), \
                 patch.object(EXPORT, "read_xattr", return_value=b"u:object_r:fuse:s0"):
                with self.assertRaisesRegex(ValueError, "Host FUSE label"):
                    EXPORT.export_partition(mount, "system", output, content_only=True)
            self.assertFalse((output / "system").exists())

    def test_metadata_only_never_copies_partition_files(self):
        with tempfile.TemporaryDirectory() as temp:
            top = Path(temp)
            mount, output = top / "mount", top / "out"
            mount.mkdir()
            output.mkdir()
            (mount / "fixture").write_text("not copied")
            with patch.object(EXPORT.os.path, "ismount", return_value=True), \
                 patch.object(EXPORT, "capabilities", return_value=0), \
                 patch.object(EXPORT, "read_xattr", return_value=b"u:object_r:system_file:s0"), \
                 patch.object(EXPORT, "copy_contents", side_effect=AssertionError("no content copy")), \
                 patch.object(EXPORT.subprocess, "run", side_effect=AssertionError("no rsync")):
                EXPORT.export_partition(mount, "system", output, metadata_only=True)
            self.assertFalse((output / "system").exists())
            self.assertIn("/system/fixture u:object_r:system_file:s0",
                          (output / "file_context-system").read_text())

    def test_scoped_copy_and_original_android_metadata(self):
        with tempfile.TemporaryDirectory() as temp:
            top = Path(temp)
            mount, output = top / "mount", top / "out"
            folder = mount / "bin"
            folder.mkdir(parents=True)
            output.mkdir()
            binary = folder / "toybox"
            binary.write_bytes(b"fixture")
            binary.chmod(0o555)
            (folder / "install").symlink_to("/system/bin/toybox")
            os.link(binary, folder / "toybox-hardlink")
            (mount / "lost+found").mkdir()

            def xattr(path, name, *, follow_symlinks):
                self.assertFalse(follow_symlinks)
                if name == "security.selinux":
                    return b"u:object_r:system_file:s0\0"
                self.assertEqual("security.capability", name)
                if path == binary:
                    return struct.pack("<5I", 0x02000001, 1024, 0, 0, 0)
                raise OSError(errno.ENODATA, "no capability")

            unsupported = OSError(errno.EOPNOTSUPP, "no chmod support")
            with patch.object(EXPORT.os.path, "ismount", return_value=True), \
                 patch.object(EXPORT.os, "getxattr", side_effect=xattr), \
                 patch.object(EXPORT.os, "chmod", side_effect=unsupported), \
                 patch.object(EXPORT.subprocess, "run", side_effect=AssertionError("no rsync")):
                EXPORT.export_partition(mount, "system", output, content_only=True)

            stage = output / "system"
            files = stage / "bin"
            self.assertEqual(b"fixture", (files / "toybox").read_bytes())
            self.assertEqual("/system/bin/toybox", os.readlink(files / "install"))
            self.assertTrue(os.path.samefile(files / "toybox", files / "toybox-hardlink"))
            self.assertEqual(0o700, stat.S_IMODE((files / "toybox").stat().st_mode))
            self.assertFalse((stage / "lost+found").exists())
            st = binary.stat()
            self.assertIn(f"system/bin/toybox {st.st_uid} {st.st_gid} 555 capabilities=0x400",
                          (output / "fs_config-system").read_text())
            self.assertIn("/system/bin/install u:object_r:system_file:s0",
                          (output / "file_context-system").read_text())

    def test_native32_filters_content_and_native_metadata(self):
        with tempfile.TemporaryDirectory() as temp:
            top = Path(temp)
            mount, output = top / "mount", top / "out"
            output.mkdir()
            for name in (*EXPORT.NATIVE32_FILES, "system/lib/libfoo.so",
                         "system/lib/egl/special.so", "system/lib/modules/ignored",
                         "system/lib64/libfoo.so", "system/framework/a.jar"):
                path = mount / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b"fixture")
            (mount / "system/lib/liblink.so").symlink_to("libfoo.so")
            with patch.object(EXPORT.os.path, "ismount", return_value=True), \
                 patch.object(EXPORT, "capabilities", return_value=0), \
                 patch.object(EXPORT, "read_xattr", return_value=b"u:object_r:system_file:s0"):
                EXPORT.export_partition(mount, "system", output, native32_only=True)
                stage = output / "system"
                self.assertTrue((stage / "system/bin/bootstrap/linker").is_file())
                self.assertTrue((stage / "system/lib/egl/special.so").is_file())
                self.assertEqual("libfoo.so", os.readlink(stage / "system/lib/liblink.so"))
                for excluded in ("system/lib64", "system/lib/modules", "system/framework"):
                    self.assertFalse((stage / excluded).exists())
                    self.assertNotIn(excluded, (output / "file_context-system").read_text())
                self.assertIn("system/bin/bootstrap/linker", (output / "fs_config-system").read_text())
                (mount / "system/bin/linker").unlink()
                with self.assertRaisesRegex(ValueError, "Missing ARM32 input"):
                    EXPORT.export_partition(mount, "system", output, native32_only=True)


if __name__ == "__main__":
    unittest.main()
