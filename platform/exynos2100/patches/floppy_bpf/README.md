# Floppy 5.10 One UI 9.5 kernel work

## Images in ../floppy_kernel

Source: FlopKernel-Series/flop_exynos2100_kernel-5.10, branch floppy-rebound,
at commit 86786804a2ee150cf3da7cc51152ff513b31edce (2026-12-22). There is no
official 5.10 release yet, the latest one (v1.1.2) is still based on 5.4.

Apply the patches in the 86786804a2ee folder, then run
`BOOT_OS_VERSION=17.0.0 DO_ZIP=0 DO_TAR=0 bash kernel_build/ckbuild.sh exynos2100 k`
and copy boot_oneui.img (as boot.img), vendor_boot.img and the dtbo images from kernel_build/images:

- 0001 rebases patches 0001, 0003, 0004 and 0005 below, adds the
  setsockopt/getsockopt (SO_MARK) support for the UDP sendmsg hooks from the
  previous 5.4 kernel of t2s, and enables the full 5.15 uname mode by default.
  The images are flashed without AnyKernel3, which would enable that mode.
- 0002 keeps reporting KernelSU Next UAPI 6 to match ../ksud. UAPI 7 only
  adds new calls.
- 0003 enables the laser AF driver of p3s, which the unified config leaves out.
- 0004 adds the SX9360 grip sensor driver of p3s and t2s, ported from the 5.4
  kernel.

Patches 0006 and 0007 below are not needed anymore. That revision registers the
extra firmware controls of ABOX when the sound component is probed instead of
during runtime resume, and ignores the wakeup IPI without ACPI. The remaining
control registration in runtime resume needs the "mixer-control" property, which
no exynos2100 device tree sets.

These images haven't been booted on a device yet. The Floppy 5.4 images t2s
used before are in commit 441e490e (target/t2s/patches/floppy_kernel).

The sections below describe the older 7c147c75ee11 revision.

## t2s source and patches

Use FlopKernel-Series/flop_exynos2100_kernel-5.10, branch floppy-rebound,
at commit 7c147c75ee118173aca4e357a949d2043c574154. This is the source
revision named by the Floppy v2.0.0 KernelSU Next ZIP from 2026-12-06. It
contains t2s DTBO sources, KernelSU Next and SUSFS, and the unified config.

Apply 0001-Backport-OneUI-bind-permission-flags.patch,
0003-Declare-KSUNext-preinit-argument-type.patch,
0004-Allow-netns-cookie-for-sockops.patch,
0005-Allow-netns-cookie-for-cgroup-sockopt.patch, and
0006-Defer-ABOX-firmware-controls-outside-runtime-resume.patch, followed by
0007-Handle-wakeup-IPI-without-ACPI.patch to this revision. Patch 0001
accepts cgroup BPF bind return flags while preserving
the four-argument exported runner and privileged-port checks. Patch 0003
declares the pointer type used by the KernelSU Next preinit stub so Clang 23
can build it with warnings treated as errors. Patches 0004 and 0005 expose
the network namespace cookie helper to sock-ops and cgroup socket-option
programs. Patch 0006 defers ABOX control registration to avoid a boot-time
ALSA lock inversion.
Patch 0007 handles wakeup IPIs on t2s without an ACPI parking protocol.

Build with the source tree's vendor/exynos2100-perf_defconfig,
vendor/unified.config, ksunext.config and droidspaces.config. Run
kernel_build/ckbuild.sh exynos2100 kq to build the Image, all modules,
vendor_boot and all device DTBOs. The exynos2100 target includes t2s. The
source's mkbootimg submodule and the floppy-unity-v2 AnyKernel3 branch are
needed for ZIP packaging. The source config has BPF syscall and cgroup BPF
enabled; it does not enable BTF.

The first built ZIP passed its archive check. Its vendor_boot contains 292 modules
with one matching 5.10.275 vermagic, and its module names, modules.load,
fstab entries and DTB match the original Floppy v2.0.0 ZIP. The compiled
vmlinux exports both the old BPF sockaddr runner and the new flags runner.
The first t2s flash reached Android init, but netbpfload rejected the visible
5.10 kernel version and init rebooted with bpfloader-failed.

## Android 17 BPF loader gate

The saved t2s logcat says "Android 26Q3 requires kernel 5.15" before any BPF
program load. The installed ROM has no /vendor/etc/fkdef or /cache/fk_feat,
and the floppy-unity-v2 AnyKernel3 branch leaves its BPF autodetection rule
commented out. Thus the Image retains uname_bpf_spoof=0 even though the
source config enables CONFIG_FAKE_UNAME_5_15.

Apply anykernel3/0001-Enable-OneUI-BPF-compatibility-mode.patch to that
AnyKernel3 branch before packaging. It activates the installer's existing
One UI 8.5+ detection and selects mode 2 on this Android 17/One UI 9.5 ROM.
Also apply anykernel3/0002-Check-recovery-system-root-and-BPF-patch.patch.
Recovery mounts the ROM at /system_root and may bind it at /system. The
second patch includes /system_root/system/build.prop in the One UI gate and
aborts before flashing if the Image did not receive the selected mode.
The kernel then reports 5.15.200 only to the selected root BPF loader
processes. This should clear the observed version gate; it does not add
missing 5.15 BPF features. Runtime BPF loading and boot still need testing.

The S948B Tethering APEX (373040320) includes 5.10 and 5.15 program
variants. Its dscpPolicy@funcs.o 5.15 variant calls helper 164, which this
kernel does not provide; dscpPolicy.o has a same-name variant without that
helper. Program selection and pinning order need runtime confirmation. Treat
the revised ZIP as a boot test until netbpfload completes on t2s.

## Second t2s boot result

The BPF mode 2 ZIP cleared the kernel-version gate. The next logcat shows
netbpfload loading several S948B objects, then failing on netd.o's
sockops_prog_5_15: the verifier rejects bpf_get_netns_cookie (helper 122)
for sock-ops programs. netbpfload reports a critical BPF load failure and
init again reboots with bpfloader-failed. This source already implements the
helper for socket and socket-address programs, so 0004 adds the sock-ops
callback and registers it with the sock-ops helper selector, matching the
upstream implementation. The verifier also logs a BTF context warning; it
continues to instruction validation, so the helper failure is the immediate
cause.

## Third t2s boot result

After the sock-ops patch, netd.o's sockops_prog_5_15 loads. Its
getsockopt_prog_5_15_v then fails on the same helper 122 for cgroup socket
option programs; the setsockopt variant also calls helper 122. The 5.10
source's cgroup socket option helper selector lacks it. Patch 0005 adds the
upstream socket-option callback, reading the existing atomic network
namespace cookie and handling a null context as the initial namespace.
The next t2s boot confirmed that netbpfload passed this stage.

The extracted S948B system and vendor BPF objects contain no call to helper
174. A lock contention metrics object calls helper 158, which this source
does not provide. That program is outside the bind backport and remains a
runtime compatibility limit.

## Fourth t2s boot result

The sockopt ZIP passed netbpfload and reached system_server. At 14:29 and
14:31 UTC on 2026-12-08, the platform watchdog reported that system_server's
main thread had been blocked for 70 seconds. Bootchecker then requested
`reboot,rescueparty_by_bootchecker R2`. The ANR traces show system_server
waiting for AudioFlinger and AudioPolicyService. Audioserver is waiting on
the t2s 32-bit vendor audio HAL. The HAL is in `abox_ctl_get`, waiting for
ABOX runtime resume. At the same time the resume worker is in `snd_ctl_add`,
waiting for the ALSA controls write lock held for reading by that HAL ioctl.
Disassembly of the built ABOX module maps the blocked
`abox_runtime_resume+0x678` call to `abox_ext_bin_add_controls`.

Patch 0006 schedules extra-firmware ALSA control registration on the existing
component work item after firmware loading. The resume callback can then
complete and release the HAL ioctl without waiting for the controls write
lock. It retains the t2s vendor HAL and ABOX firmware. The patch has yet to
be confirmed by a device boot.

## Wakeup IPI logging

The fourth boot trace also contains thousands of `Unknown IPI message 0x6`
lines from CPU0. The arm64 IPI table identifies 0x6 as `IPI_WAKEUP`, but this
build handles that IPI only when the ACPI parking protocol is enabled. Patch
0007 makes the wakeup handler a no-op on non-ACPI t2s, while keeping the ACPI
validity check when configured. This removes the critical-log flood. It is
not the observed cause of the AudioService watchdog and needs device testing.

## Older cb0e44 experiment

0002-Fix-public-5.10-source-compatibility.patch, config.fragment and the
susfs/ files target the older cb0e44cdd7b6507e1f58ba203629cc43ae7f13a1
source experiment. That revision lacks a t2s tree, and its image-extracted
config is a stale 5.4 config. Do not apply those files or use that build as
a t2s flash image.
