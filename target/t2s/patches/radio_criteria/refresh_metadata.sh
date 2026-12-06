#!/usr/bin/env bash
# Regenerate Android's detached fs-verity metadata for a finished t2s
# telephony-common.jar. Run after APKTool has produced the final ZIP bytes.
set -euo pipefail

if [[ $# != 1 || "${1##*/}" != telephony-common.jar || ! -f "$1" || ! -f "$1.fsv_meta" ]]; then
    echo "Usage: $0 <path/to/telephony-common.jar> (existing .fsv_meta required)" >&2
    exit 2
fi
jar="$1"
header="$(od -An -tx1 -N8 -- "$jar.fsv_meta" | tr -d '[:space:]')"
signature_length="$(od -An -tx1 -j260 -N4 -- "$jar.fsv_meta" | tr -d '[:space:]')"
if [[ "$header" != 0100000001010c00 || "$signature_length" != 00000000 ]]; then
    echo "Expected unsigned Android format 1 with 4 KiB blocks and SHA-256" >&2
    exit 1
fi
tmp="$(mktemp -d -- "$(dirname -- "$jar")/.radio-verity.XXXXXXXX")"
trap 'rm -f -- "$tmp/descriptor" "$tmp/tree" "$tmp/metadata" "$tmp/output"; rmdir -- "$tmp"' EXIT

fsverity digest --hash-alg=sha256 --block-size=4096 --out-descriptor="$tmp/descriptor" \
    --out-merkle-tree="$tmp/tree" "$jar"
[[ "$(stat -c %s -- "$tmp/descriptor")" == 256 ]]
# Android FsVerityMetadata version 1 (little endian), descriptor, unsigned
# signature length, padding to 4096 bytes, then the fs-verity Merkle tree.
printf '\001\000\000\000' > "$tmp/metadata"
cat "$tmp/descriptor" >> "$tmp/metadata"
truncate -s 4096 -- "$tmp/metadata"
cat "$tmp/tree" >> "$tmp/metadata"
# Preserve the existing file attributes and publish only a complete sidecar.
cp --preserve=all -- "$jar.fsv_meta" "$tmp/output"
cat "$tmp/metadata" > "$tmp/output"
mv -fT -- "$tmp/output" "$jar.fsv_meta"
