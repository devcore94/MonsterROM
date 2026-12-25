# Releasing an update

MonsterROM Updates reads these files from the `seventeenQPR2` branch of `devcore94/MonsterROM`:

- `unica/mods/choidujour/manifest.json`: the available builds
- `unica/mods/choidujour/updates/<ro.unica.version>.txt`: the plain text changelog of a build

To release an update:

1. Build the official zips with `run_cmd make_rom -z`. Zips which aren't signed with the MonsterROM OTA key are skipped in step 3, as the app rejects them.
2. Write the changelog in this folder, e.g. `3.2.1+-1a2b3c4d.txt`.
3. Generate the manifest. GitHub release assets must be smaller than 2 GiB, so bigger zips have to be split. The app joins the parts again:

   ```bash
   run_cmd generate_ota_manifest --url https://github.com/devcore94/MonsterROM/releases/download/<tag> --split out/ota out
   ```

4. Upload the files listed in the manifest to that release: the parts in `out/ota`, and the zips which didn't need to be split.
5. Push `manifest.json` and the changelog to `seventeenQPR2`. Do this last, or the app will offer files which don't exist yet.
