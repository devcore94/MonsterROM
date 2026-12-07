# Floppy 5.10 One UI 9.5 kernel work

## t2s source and patches

Use FlopKernel-Series/flop_exynos2100_kernel-5.10, branch floppy-rebound,
at commit 7c147c75ee118173aca4e357a949d2043c574154. This is the source
revision named by the Floppy v2.0.0 KernelSU Next ZIP from 2026-12-06. It
contains t2s DTBO sources, KernelSU Next and SUSFS, and the unified config.

Apply 0001-Backport-OneUI-bind-permission-flags.patch and
0003-Declare-KSUNext-preinit-argument-type.patch to this revision. The first
patch accepts cgroup BPF bind return flags while preserving the original
four-argument exported runner and privileged-port checks. The second declares
the pointer type used by the KernelSU Next preinit stub so Clang 23 can build
it with warnings treated as errors.

Build with the source tree's vendor/exynos2100-perf_defconfig,
vendor/unified.config, ksunext.config and droidspaces.config. Run
kernel_build/ckbuild.sh exynos2100 kq to build the Image, all modules,
vendor_boot and all device DTBOs. The exynos2100 target includes t2s. The
source's mkbootimg submodule and the floppy-unity-v2 AnyKernel3 branch are
needed for ZIP packaging. The source config has BPF syscall and cgroup BPF
enabled; it does not enable BTF.

The built ZIP passed its archive check. Its vendor_boot contains 292 modules
with one matching 5.10.275 vermagic, and its module names, modules.load,
fstab entries and DTB match the original Floppy v2.0.0 ZIP. The compiled
vmlinux exports both the old BPF sockaddr runner and the new flags runner.
This verifies build and package consistency; boot and root access still need
testing on t2s. No device was flashed during this build.

The extracted S948B system and vendor BPF objects contain no call to helper
174. A lock contention metrics object calls helper 158, which this source
does not provide. That program is outside the bind backport and remains a
runtime compatibility limit.

## Older cb0e44 experiment

0002-Fix-public-5.10-source-compatibility.patch, config.fragment and the
susfs/ files target the older cb0e44cdd7b6507e1f58ba203629cc43ae7f13a1
source experiment. That revision lacks a t2s tree, and its image-extracted
config is a stale 5.4 config. Do not apply those files or use that build as
a t2s flash image.
