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

The resulting tree is `out/fw/SM-S948B_EUX`. Its vendor and ODM are
reference data only. Do not copy the Ultra's vendor, ODM, boot or modem
onto the SM-G996B. The S21+'s `t2s` firmware and kernel remain the target
hardware base.

Before enabling this donor in the ROM build, validate the `m3q` source
properties and system/product/system_ext overlays against the build's
`m2s` assumptions. In particular, audit the runtime and i18n APEXs before
rebuilding their ARM32 providers, rebase framework patches against the
Ultra APKs/JARs, and check the signing and SELinux changes against the
new donor. The current `run_cmd make_rom -z` still uses the S26+ profile.
This import path does not produce a flashable ZIP.

```bash
python3 -B -m unittest discover -s .github/tests -p test_m3q_odin_zip.py -v
```
