#!/usr/bin/env python3
"""Generate or update MonsterUpdater OTA JSON manifests.

Interactive mode (just run with no arguments):
    python3 scripts/generate_ota_json.py

CLI mode:
    python3 scripts/generate_ota_json.py \
        --device o1s \
        --zip out/MonsterROM_9.6.2-39fc1f625-dirty-9.6.2-ab97c8cf3-sign.zip \
        --channel prerelease \
        --changelog "- Restore Hide developer status\\n- Restore launcher animation type" \
        --feed-dir /tmp/updater
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import getpass
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SOURCEFORGE_BASE = "https://downloads.sourceforge.net/project/monsterrom"
CHANNELS = ("release", "prerelease", "internal")


def human_size(num_bytes: int) -> str:
    if num_bytes >= 1024**3:
        return f"{num_bytes / (1024**3):.2f} GB"
    return f"{num_bytes / (1024**2):.0f} MB"


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def infer_version(zip_name: str) -> tuple[str, str] | tuple[None, None]:
    tokens = re.findall(r"\d+\.\d+\.\d+(?:-[0-9a-f]{7,12}(?:-dirty)?)?", zip_name)
    if tokens:
        rom_version = tokens[-1]
        return rom_version, rom_version.split("-", 1)[0]
    matches = re.findall(r"(\d+\.\d+\.\d+)(?:-[A-Za-z0-9._]+)?", zip_name)
    if matches:
        return matches[-1], matches[-1].split("-", 1)[0]
    return None, None


def infer_device(zip_name: str) -> str:
    lower = zip_name.lower()
    if "t2s" in lower:
        return "t2s"
    return "o1s"


def channel_rel_path(channel: str, device: str) -> Path:
    if channel == "release":
        return Path("ota") / f"update_{device}.json"
    if channel == "prerelease":
        return Path("ota") / "prerelease" / f"update_{device}.json"
    if channel == "internal":
        return Path("ota") / "internal" / f"update_{device}.json"
    sys.exit(f"Error: unknown channel '{channel}'")


def encrypt_internal_payload(plaintext: str, password: str, iterations: int = 120_000) -> str:
    """Encrypt JSON payload compatible with MonsterUpdater ChannelCrypto.kt."""
    try:
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        from cryptography.hazmat.primitives.hashes import SHA256
        from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC
    except ImportError:
        sys.exit("Error: 'cryptography' package is required for --password encryption (pip install cryptography).")

    salt = os.urandom(16)
    iv = os.urandom(12)
    kdf = PBKDF2HMAC(algorithm=SHA256(), length=32, salt=salt, iterations=iterations)
    key = kdf.derive(password.encode("utf-8"))
    ct = AESGCM(key).encrypt(iv, plaintext.encode("utf-8"), None)
    envelope = {
        "enc": "aes-256-gcm",
        "iter": iterations,
        "salt": base64.b64encode(salt).decode("ascii"),
        "iv": base64.b64encode(iv).decode("ascii"),
        "ct": base64.b64encode(ct).decode("ascii"),
    }
    return json.dumps(envelope, indent=2) + "\n"


def prompt(label: str, default: str | None = None) -> str:
    suffix = f" [{default}]" if default else ""
    value = input(f"{label}{suffix}: ").strip()
    return value if value else (default or "")


def find_ota_zips() -> list[Path]:
    out_dir = Path("out")
    if not out_dir.is_dir():
        return []
    zips = [
        p for p in out_dir.glob("*.zip")
        if p.is_file() and not p.name.endswith("-target_files.zip")
    ]
    return sorted(zips, key=lambda p: p.stat().st_mtime, reverse=True)


def run_interactive() -> int:
    print("=== MonsterROM OTA JSON Generator ===\n")

    # 1. Select OTA zip
    zips = find_ota_zips()
    zip_path: Path | None = None
    if zips:
        print("Verfügbare OTA-ZIPs in out/:")
        for idx, z in enumerate(zips, 1):
            print(f"  {idx}) {z.name} ({human_size(z.stat().st_size)})")
        choice = prompt("Nummer wählen oder Pfad eingeben", "1")
        if choice.isdigit() and 1 <= int(choice) <= len(zips):
            zip_path = zips[int(choice) - 1]
        else:
            zip_path = Path(choice)
    else:
        zip_path = Path(prompt("Pfad zur signierten OTA-ZIP"))

    zip_path = zip_path.expanduser().resolve()
    if not zip_path.is_file():
        sys.exit(f"Fehler: Datei nicht gefunden: {zip_path}")
    if zip_path.name.endswith("-target_files.zip"):
        sys.exit(f"Fehler: '{zip_path.name}' ist eine target-files-ZIP, keine OTA-ZIP.")

    # 2. Device
    default_dev = infer_device(zip_path.name)
    device = prompt("Gerät (o1s / t2s)", default_dev).lower()

    # 3. Channel
    print("\nUpdate-Kanal:")
    print("  1) release")
    print("  2) prerelease")
    print("  3) internal")
    ch_choice = prompt("Kanal wählen", "2")
    ch_map = {"1": "release", "2": "prerelease", "3": "internal"}
    channel = ch_map.get(ch_choice, ch_choice if ch_choice in CHANNELS else "prerelease")

    # 4. Version & date
    inferred_ver, _ = infer_version(zip_path.name)
    rom_version = prompt("ROM-Version", inferred_ver or "")
    if not rom_version:
        sys.exit("Fehler: ROM-Version darf nicht leer sein.")
    default_date = dt.date.today().strftime("%B %-d, %Y")
    rom_date = prompt("Datum", default_date)

    # 5. Download URL
    default_url = f"{SOURCEFORGE_BASE}/{device}/{zip_path.name}"
    download_url = prompt("Download-URL", default_url)

    # 6. Changelog
    print("\nChangelog eingeben (eine Zeile pro Punkt, leere Zeile zum Beenden):")
    lines: list[str] = []
    while True:
        line = input()
        if not line.strip():
            break
        lines.append(line.rstrip())
    changelog_md = "\n".join(lines).strip()

    # 7. Optional encryption password for internal channel
    password: str | None = None
    if channel == "internal":
        pw = getpass.getpass("Passwort für Internal-Verschlüsselung (leer lassen = unverschlüsselt): ").strip()
        password = pw or None

    # 8. Max entries & push target
    push_answer = prompt("\nDirekt auf Branch 'fork/updater' committen und pushen? (j/n)", "n").lower()
    do_push = push_answer in ("j", "ja", "y", "yes")

    wt_dir: Path | None = None
    feed_dir = Path("out/updater")
    if do_push:
        wt_dir = Path(tempfile.mkdtemp(prefix="monsterrom_updater_wt_"))
        try:
            subprocess.run(["git", "fetch", "fork", "updater:refs/remotes/fork/updater"], check=True)
            shutil.rmtree(wt_dir)
            subprocess.run(["git", "worktree", "add", "-B", "updater", str(wt_dir), "fork/updater"], check=True)
            feed_dir = wt_dir
        except subprocess.CalledProcessError as exc:
            shutil.rmtree(wt_dir, ignore_errors=True)
            sys.exit(f"Fehler beim Vorbereiten des updater-Worktrees: {exc}")
    else:
        feed_dir = Path(prompt("Zielordner für die JSON-Datei", "out/updater"))

    try:
        target_json = write_manifest(
            device=device,
            zip_path=zip_path,
            channel=channel,
            rom_version=rom_version,
            rom_date=rom_date,
            download_url=download_url,
            changelog_md=changelog_md,
            feed_dir=feed_dir,
            password=password,
            max_entries=5,
        )
        if do_push and wt_dir is not None:
            rel = target_json.relative_to(wt_dir)
            subprocess.run(["git", "-C", str(wt_dir), "add", str(rel)], check=True)
            msg = f"ota: {device}: register {rom_version} ({channel})"
            subprocess.run(["git", "-C", str(wt_dir), "commit", "-m", msg], check=True)
            subprocess.run(["git", "-C", str(wt_dir), "push", "fork", "updater"], check=True)
            print(f"\nErfolgreich nach fork/updater gepusht: {msg}")
    finally:
        if wt_dir is not None and wt_dir.exists():
            subprocess.run(["git", "worktree", "remove", "--force", str(wt_dir)], check=False)
            shutil.rmtree(wt_dir, ignore_errors=True)

    return 0


def write_manifest(
    *,
    device: str,
    zip_path: Path,
    channel: str,
    rom_version: str,
    rom_date: str,
    download_url: str,
    changelog_md: str,
    feed_dir: Path,
    password: str | None,
    max_entries: int,
) -> Path:
    short_version = rom_version.split("-", 1)[0]
    file_size = human_size(zip_path.stat().st_size)
    print("\nBerechne SHA-256…")
    digest = sha256_file(zip_path)

    target_json = feed_dir / channel_rel_path(channel, device)
    target_json.parent.mkdir(parents=True, exist_ok=True)

    existing_updates: list[dict] = []
    if target_json.is_file():
        raw = target_json.read_text(encoding="utf-8")
        try:
            data = json.loads(raw)
            if isinstance(data, dict) and isinstance(data.get("updates"), list):
                existing_updates = [u for u in data["updates"] if u.get("zip_name") != zip_path.name]
        except json.JSONDecodeError:
            sys.exit(f"Error: existing file is not valid JSON (or is encrypted): {target_json}")

    new_entry = {
        "zip_name": zip_path.name,
        "rom_version": rom_version,
        "rom_date": rom_date,
        "file_size": file_size,
        "download_url": download_url,
        "sha256": digest,
        "changelog_md": changelog_md,
    }

    manifest = {
        "rom_name": f"MonsterROM {short_version}",
        "rom_device": device,
        "updates": [new_entry, *existing_updates][: max(1, max_entries)],
    }

    rendered = json.dumps(manifest, indent=2, ensure_ascii=False) + "\n"
    if channel == "internal" and password:
        rendered = encrypt_internal_payload(rendered, password)

    target_json.write_text(rendered, encoding="utf-8")
    print(f"Updated {target_json}")
    print(f"  version: {rom_version}")
    print(f"  size:    {file_size}")
    print(f"  sha256:  {digest}")
    print(f"  url:     {download_url}")
    return target_json


def main() -> int:
    if len(sys.argv) == 1:
        return run_interactive()

    parser = argparse.ArgumentParser(description="Generate or update MonsterUpdater OTA JSON feeds.")
    parser.add_argument("--device", required=True, help="Target device codename (e.g. o1s, t2s)")
    parser.add_argument("--zip", required=True, type=Path, help="Path to signed OTA zip file")
    parser.add_argument("--channel", choices=CHANNELS, default="release")
    parser.add_argument("--version", help="Override inferred ROM version (e.g. 9.6.2-ab97c8cf3)")
    parser.add_argument("--date", help="Override date string (default: today, e.g. 'December 26, 2026')")
    parser.add_argument("--url", help="Override download URL (default: SourceForge project URL)")
    parser.add_argument("--changelog", default="", help="Changelog markdown string (literal \\n allowed)")
    parser.add_argument("--changelog-file", type=Path, help="Read changelog markdown from a file")
    parser.add_argument("--feed-dir", type=Path, default=Path("out/updater"), help="Root directory containing ota/ JSON files")
    parser.add_argument("--password", help="Encrypt internal channel JSON using AES-256-GCM (ChannelCrypto compatible)")
    parser.add_argument("--max-entries", type=int, default=5, help="Maximum update entries to keep per feed (default: 5)")
    args = parser.parse_args()

    zip_path = args.zip.resolve()
    if not zip_path.is_file():
        sys.exit(f"Error: zip file not found: {zip_path}")
    if zip_path.name.endswith("-target_files.zip"):
        sys.exit(f"Error: refusing to add target-files zip '{zip_path.name}' to OTA feed.")

    inferred_version, _ = infer_version(zip_path.name)
    rom_version = args.version or inferred_version
    if not rom_version:
        sys.exit(f"Error: could not infer ROM version from '{zip_path.name}'. Pass --version explicitly.")

    rom_date = args.date or dt.date.today().strftime("%B %-d, %Y")
    download_url = args.url or f"{SOURCEFORGE_BASE}/{args.device}/{zip_path.name}"

    if args.changelog_file:
        changelog_md = args.changelog_file.read_text(encoding="utf-8").strip()
    else:
        changelog_md = args.changelog.replace("\\n", "\n").strip()

    write_manifest(
        device=args.device,
        zip_path=zip_path,
        channel=args.channel,
        rom_version=rom_version,
        rom_date=rom_date,
        download_url=download_url,
        changelog_md=changelog_md,
        feed_dir=args.feed_dir,
        password=args.password,
        max_entries=args.max_entries,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
