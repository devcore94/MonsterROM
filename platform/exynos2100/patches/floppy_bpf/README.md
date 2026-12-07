# Floppy 5.10 One UI 9.5 kernel work

The public source baseline is FlopKernel-Series floppy-5.10 at
cb0e44cdd7b6507e1f58ba203629cc43ae7f13a1.

## Included source changes

- 0001-Backport-OneUI-bind-permission-flags.patch adds the bind return flags
  used by Android's cgroup BPF bind programs. It preserves the existing
  four-argument sockaddr runner ABI and keeps the normal privileged-port
  checks unless a bind program explicitly requests the capability override.
- 0002-Fix-public-5.10-source-compatibility.patch updates the procfs callback
  table, fixes the Exynos EMS tick API mismatch, exports the tick helper used
  by the EMS module, and avoids the duplicate coregroup symbol when EMS is
  built in while retaining the module implementation.
- susfs/kernel_patches/ contains the pinned SUSFS v2.4.0 kernel patch and
  source headers, plus the namespace include-context fix needed by this tree.
  These files come from simonpunk/susfs4ksu commit
  088fd87d11809bc732c9d3d11f16b05af2c26b85.

The BakaSU submodule is pinned by the source repository at
44011d7bfb16c2a1fce585c4614128b8f10e780b. Keep its Git metadata when building
from a clone. Apply the two numbered patches, then the SUSFS 50_...patch.
That upstream patch has one expected include-context rejection in
fs/namespace.c on this source; it still applies its other hunks. Apply
51_fix_susfs_namespace_header.patch afterward, then copy susfs.c, susfs.h,
and susfs_def.h into their matching kernel paths.

## Config

config.fragment enables BPF syscall/cgroup support, BTF, KernelSU and SUSFS.
For this source, keep the EMS, SEC debug task, and USB link-layer test
consumers modular as shown in the fragment. Promoting those consumers to
built-in while their providers stay modular causes vmlinux link failures.

## Verification status

The patched source builds an Image with the supplied image-extracted config,
BakaSU, SUSFS, BTF, and the bind changes. A full modules build still fails
on unrelated public-source compile errors, including the missing
debug-snapshot-local.h include and panel/UFS/Samsung driver API mismatches.
The public branch contains only an r9s device tree, not a t2s tree. This
candidate is therefore not a t2s boot image and must not be flashed.

BPF helper 174 (get_attach_cookie) remains unimplemented. Upstream support
was added in Linux 5.15 for kprobe/uprobe, tracepoint, and perf-event
programs; this 5.10 backport would also need the matching attach-cookie
plumbing and the actual target program type. Do not treat the bind patch as
complete coverage of every One UI BPF program.
