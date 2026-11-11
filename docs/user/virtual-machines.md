# Run ZeeOS in a virtual machine on x86_64

Use `zeeos-<ver>-x86_64.iso` for VirtualBox, VMware, Hyper-V and QEMU on an x86_64 host. Each
product needs its own settings, and none of them has been tested with ZeeOS in this repository.
The CI tests use QEMU with OVMF firmware and their own harness, not these products. Treat the
steps below as a starting point and report anything that does not match.

Verify the ISO before you attach it. See [verify-download.md](verify-download.md).

## Before you start

- **The VM disk is a file.** Installing into a new virtual disk does not touch your host's disks.
  Deleting the VM deletes ZeeOS with it.
- **Use UEFI firmware.** ZeeOS installs for UEFI only. Legacy BIOS is not supported in v1.
- **Give the VM at least 22 GiB of disk**, the same minimum as for a PC (see
  [windows-pc.md](windows-pc.md)). For memory, 4 GiB matches the UTM bundle's settings. This is not a
  published minimum.
- **Wayland only.** The desktop runs on Wayland. Some virtual graphics adapters do not offer a
  Wayland session. If the desktop does not start, that is a known risk, not a fault in your
  settings. Report it.
- **Secure Boot.** ZeeOS boots with Secure Boot on under firmware that trusts Microsoft's UEFI CA,
  as on a PC. Whether a given hypervisor's Secure Boot setting works with ZeeOS has not been tested
  outside CI, so start with the hypervisor's default and change it only if the VM does not boot.

## VirtualBox

1. Create a new VM. Choose type Linux and version "Other Linux (64-bit)".
2. In the VM's System settings, enable EFI.
3. Give it the memory and CPU you chose. Create a new virtual disk of at least 22 GiB.
4. In Storage, attach `zeeos-<ver>-x86_64.iso` to the optical drive and start the VM.
5. Install as described in section 3 of [windows-pc.md](windows-pc.md). The disk is blank, so choose
   *Erase disk* on the VM's virtual disk.

Not tested: 3D acceleration and the display adapter setting. This guide does not cover VirtualBox
Guest Additions.

## VMware (Workstation, Player or Fusion on Intel)

1. Create a new virtual machine from an ISO, and choose the ZeeOS ISO. Pick a Linux guest type,
   with a 64-bit option. If the wizard asks for a guest OS, "Other Linux 64-bit" is a safe choice.
2. Check that the firmware is UEFI. Leave Secure Boot at the default.
3. Set the memory and CPUs, then the disk size of at least 22 GiB.
4. Start the VM and install as in section 3 of [windows-pc.md](windows-pc.md).

Not tested: any VMware product on the release gate. The release gate lists "VirtualBox/VMware on
Windows: x86_64 install" (MISSION §14), and that has not run yet.

## Hyper-V (Windows)

1. Create a new virtual machine and choose Generation 2. Generation 1 uses BIOS, which ZeeOS does
   not support in v1.
2. In the VM's security settings, leave Secure Boot on and set the Secure Boot template to
   "Microsoft UEFI Certificate Authority", which is the template Hyper-V documents for Linux guests.
   This is not something this repository tests, and the Windows template is not expected to work.
3. Attach `zeeos-<ver>-x86_64.iso` to the DVD drive, and set the first boot device to it.
4. Install as in section 3 of [windows-pc.md](windows-pc.md). Enhanced session mode may not work
   with the Wayland desktop. Use the basic console if it does not.

Not tested: Hyper-V with ZeeOS. The template choice above is a known requirement for Linux shims
on Hyper-V. It has not been checked against ZeeOS's shim.

## QEMU on a Linux host

QEMU is the emulator CI uses. The command below has the shape the CI harness prints for a Secure
Boot run (`DRY_RUN=1 ARCH=x86_64 SECUREBOOT=on vm/boot-test.sh`). It is not a supported user
command and it has not been run by the release gate. Replace the placeholders with paths on your
system.

```sh
qemu-img create -f qcow2 zeeos.qcow2 32G
cp <OVMF_VARS.secboot.fd> zeeos-vars.fd          # the firmware writes this file, so use a copy
qemu-system-x86_64 -machine q35,smm=on -accel kvm -cpu host -m 4096 -smp 4 \
  -global driver=cfi.pflash01,property=secure,value=on \
  -drive if=pflash,format=raw,unit=0,readonly=on,file=<OVMF_CODE.secboot.fd> \
  -drive if=pflash,format=raw,unit=1,file=zeeos-vars.fd \
  -drive file=zeeos.qcow2,format=qcow2 \
  -drive file=zeeos-<ver>-x86_64.iso,media=cdrom,readonly=on \
  -device virtio-gpu-pci -device qemu-xhci -device usb-kbd
```

`<OVMF_CODE.secboot.fd>` and `<OVMF_VARS.secboot.fd>` are the Secure Boot OVMF firmware files that
your distribution ships. The file names and paths vary by distribution. Use `-accel tcg` instead of
`-accel kvm` if KVM is not available. Boot the ISO first, install, then remove the `media=cdrom`
line and boot from `zeeos.qcow2`.

## Known issues

- None of the products above has been tested with ZeeOS outside CI. The results are unknown until
  the Phase 6 manual gate (MISSION §14) runs.
- Wayland may need a virtual graphics adapter that the VM does not offer. See the Wayland note above.
- The interactive installer does not run ZeeOS's BitLocker, Fast Startup or dirty-NTFS checks. These
  matter only for an install next to an existing Windows disk.
