# Galaxy S26 Ultra beta donor staging

This is a **separate import path**, not a switch for the active S26+
(`m2s`) ROM profile. It accepts the EUX/OXM Galaxy S26 Ultra Odin archive
(`SM-S948B`, `S948BXXU6ZZKU`, `m3q`), not the S26+ `S947BXXU6ZZKV`
OTA. Neither archive can substitute for the other in the importer.

```bash
prebuilts/samsung/m3qxxx/import-odin.sh --inspect /path/to/ZZKU.zip

source buildenv.sh t2s
prebuilts/samsung/m3qxxx/import-odin.sh TRUSTED_ZIP_SHA256 /path/to/ZZKU.zip
```

`--inspect` reads only the ZIP inventory; it does not authenticate the file
or read the images. Pass the SHA-256 from a trusted copy of the exact archive
for the import. The import needs a Linux build host with working FUSE,
`fuse.erofs`, `fusermount3`, `lz4`, `simg2img`, `lpunpack`, `rsync`
and Python 3. Allow at least 60 GiB free on the import volume; a full ROM
build needs additional room. The Ultra archive's super image is about
23.6 GB logically. The importer streams the AP member, exports one
partition at a time, and publishes only after verifying the build
properties. It refuses to overwrite an existing donor tree.

### Rooted Android host (Termux, outside PRoot)

Android FUSE exposes the host label rather than the stored donor label.
Use this mode only after a read-only native EROFS test mount exposes a known
label from a fixture as expected. Install the native Termux tools
as the normal app user, before switching to root:

```bash
pkg install root-repo
pkg install android-tools erofs-utils lz4 python util-linux
```

From the MonsterROM checkout in Termux's private home directory (not shared
storage), point `zip` at the downloaded archive. A trusted checksum is
preferred; a digest calculated from the downloaded copy only pins that
copy and does not authenticate its publisher.

```bash
zip="$HOME/storage/downloads/ZZKUS948Bbeta2EUX.zip"
script="$PWD/prebuilts/samsung/m3qxxx/import-odin.sh"
bash "$script" --inspect "$zip"
mkdir -p "$PWD/out/fw"
sha=$(sha256sum < "$zip"); sha=${sha%% *}
su -c "'$PREFIX/bin/env' PATH='$PREFIX/bin:/system/bin' FW_DIR='$PWD/out/fw' '$PREFIX/bin/bash' '$script' --termux-native '$(id -u):$(id -g)' '$sha' '$zip'"
```

If Downloads isn't accessible in Termux, run `termux-setup-storage` from
the normal Termux prompt and grant access. Keep the donor tree itself in
Termux private storage. `--termux-native` uses a read-only, no-exec loop mount and
hands the exported staging tree back to the Termux app user without
dereferencing symlinks. The original owner, mode and label remain in the
filesystem manifests. The Termux copy stages files and links without
trying to apply the donor permissions to the Android host.

If an older run already published a tree with FUSE labels, do not use those
manifests. With the identical ZIP and its pinned digest, pass
`MONSTERROM_METADATA_ONLY=1` after the `env` command above. This writes
fresh manifests to `out/fw/SM-S948B_EUX_native_metadata` without changing
the old donor tree or copying its files again. The importer still needs
temporary space for the super and partition images.

The resulting tree is `out/fw/SM-S948B_EUX`. Its vendor and ODM are
reference data only. Do not copy the Ultra's vendor, ODM, boot or modem
onto the SM-G996B. The S21+'s `t2s` firmware and kernel remain the target
hardware base.

To validate the two matching exports and stage a pinned development
runtime without duplicating the firmware, run from the project root:

```bash
python3 prebuilts/samsung/m3qxxx/audit-donor.py \
  --stage-runtime /path/to/Ultra-ZZKU-runtime-dev.apex
```

This creates `out/ultra/fw/SM-S948B_EUX` with links to the original donor
partitions, verified copies of the native manifests, and a separate pinned
runtime input and receipt. Treat the linked partition contents as
read-only. The existing `out/fw` trees are unchanged. This input view is
not automatically selected by `make_rom`.

Before enabling this donor in the ROM build, validate the `m3q` source
properties and system/product/system_ext overlays against the build's
`m2s` assumptions. In particular, audit the runtime and i18n APEXs before
rebuilding their ARM32 providers, rebase framework patches against the
Ultra APKs/JARs, and check the signing and SELinux changes against the
new donor. The default still uses the S26+ profile.

For a separate **work-tree-only** test on a prepared Linux host, keep the
regular S21+ and S21 FE firmware trees at `out/fw/SM-G996B_AUT` and
`out/fw/SM-G990E_THL` alongside the Ultra inputs. Use a full checkout and
the usual MonsterROM host tools in `out/tools`:

```bash
source buildenv.sh --ultra t2s
run_cmd make_rom -x
```

This profile uses `out/ultra` for outputs, verifies the paired Ultra inputs,
uses the local S21+ vendor/ODM and t2s kernel, and selects the pinned Ultra
runtime while retaining the matching i18n hybrid. It temporarily inherits
S26+ feature defaults for testing. Do not treat it as device-qualified:
the build rejects packaging, does not create a flashable ZIP, and may stop
on donor-specific patches or host tools that have not yet been validated.

```bash
python3 -B -m unittest discover -s .github/tests -p test_m3q_odin_zip.py -v
```

### Stock S21+ input on a rooted Termux host

This imports the AUT HZC2 AP for the Ultra development work tree only.
Run from the checkout in private Termux storage, outside PRoot. It does not
replace an existing import, use live device partitions, extract modem data,
or create flashable output. It does not substitute for the release firmware
extractor, which generates additional boot/AVB and partition metadata.

```bash
zip="/path/to/G996BXXSJHZC2_AUT.zip"
script="$PWD/prebuilts/samsung/m3qxxx/import-stock-t2s.sh"
bash "$script" --inspect "$zip"
# Use a trusted SHA-256 if available; a local hash only pins your copy.
sha=$(sha256sum < "$zip"); sha=${sha%% *}
su -c "'$PREFIX/bin/env' PATH='$PREFIX/bin:/system/bin' FW_DIR='$PWD/out/fw' '$PREFIX/bin/bash' '$script' --termux-native '$(id -u):$(id -g)' '$sha' '$zip'"
```

The importer checks for at least 32 GiB of free working space, verifies the
AP member CRC and mounted system build, and stages `out/fw/SM-G996B_AUT`
with stock boot and native filesystem manifests. The S21 FE input is separate.

### Stock S21 FE ARM32 input (Ultra work-tree only)

Use the G990EXXSOHZH4 firmware ZIP or its AP-only ZIP and pass
`--fe-arm32` before `--inspect` and `--termux-native` in the examples above.
This path requires at least 24 GiB free before import. It expands the AP's
system image but retains only the build property, ARM32 library tree (not
kernel modules), three runtime executables, and their native metadata. It
writes `out/fw/SM-G990E_THL_arm32`; the isolated Ultra profile accepts that
subset without presenting it as a full stock input to the default profile.


### Ultra smoke work tree without S21 FE

```bash
source buildenv.sh --ultra-smoke t2s
run_cmd make_rom -x
```

This checks the staged Ultra donor and local S21+ inputs and creates the
isolated `out/ultra/smoke/t2s/work_dir`. It copies the donor userspace and
target vendor, ODM and stock kernel, and applies the usual initial property
and partition-layout adjustments. It does not import S21 FE libraries,
install the ARM32 APEX replacements, apply ROM modules, edit or sign APEXs,
or package a ROM. Stock boot image signatures are left intact. The output
is only for inspection. Use Linux with an rsync version supporting
`--mkpath` and enough space for another copy of the input partitions.

To measure the smoke tree using its Android manifests without building a
ROM or using root:

```bash
bash prebuilts/samsung/m3qxxx/check-smoke-erofs.sh --check-tool
bash prebuilts/samsung/m3qxxx/check-smoke-erofs.sh
```

If no compatible tool is found, `--build-tool` in Ubuntu builds just
`mkfs.erofs` from MonsterROM's pinned dependency (requires CMake, Clang,
Make and Git). A plain distribution tool may lack the Android metadata
flags. The actual probe writes and deletes one scratch image at a time,
requires 14 GiB free, and reports the measured margin **before AVB**.

After staging, `run_cmd make_rom -x --smoke-patches` rebuilds the isolated
smoke tree and additionally runs only the t2s SELinux and document-scan
modules. It verifies the installed stock 30.0 mappings and both patched
libraries, then stops. No ARM32 stage, Apktool, APEX signing or packaging
is run. A normal `make_rom -x` in the smoke profile still stops after copying.
