# Floppy 5.10 One UI 9.5 BPF support

The kernel source patch is based on the public FlopKernel-Series
floppy-5.10 branch at cb0e44cdd7b6507e1f58ba203629cc43ae7f13a1.

The bind patch backports cgroup IPv4/IPv6 bind return flags used by Android
netd. It preserves the existing exported four-argument sockaddr runner ABI
and retains the kernel's local-port and privileged-port checks unless the
attached bind program explicitly requests the capability override.

config.fragment enables vmlinux BTF. Build with CONFIG_DEBUG_INFO enabled,
DWARF4, and pahole available. The supplied Floppy v2 image has
CONFIG_DEBUG_INFO_BTF disabled.

This patch set does not add the newer BPF attach-cookie API (helper 174).
That API is not present in the public 5.10 source and requires more than a
helper-ID stub. BPF programs that require attach cookies remain unsupported.

The public cb0e44 source produced an Image using its native 9s defconfig.
That configuration does not include t2s display and device support, so the
Image is not a t2s kernel and no flashable ZIP was made. KernelSU and SUSFS
were also disabled because this source snapshot lacks the required BakaSU
submodule metadata. Do not flash this candidate on t2s.

The candidate release string matches the supplied module vermagic, but its
source and configuration are not the exact g7c147c75ee11 t2s build. This
Image is only a build artifact for inspection; it does not establish that the
BPF changes boot on t2s. Obtain the matching source and BakaSU submodule to
produce a t2s flash build.
