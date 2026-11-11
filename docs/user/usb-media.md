# Make a bootable USB drive

Writing the ISO to a USB drive erases everything on that drive. Use an empty drive, or copy off
anything you need first. Writing to the wrong drive erases that drive too, so check the drive
name and size before you start.

Verify the image first. See [verify-download.md](verify-download.md).

The ISO is a hybrid image. It can be written straight to a drive, so you do not need to unpack it.
The USB drive must be at least as large as the ISO file.

## Status

The repository's CI boots the ISO in QEMU. It does not write the ISO to a USB drive or boot from
one. Rufus, Etcher and `dd` steps below are not yet tested by the release gate (MISSION §14).

## Windows: Rufus or Etcher

Both tools are third-party software. ZeeOS does not ship them, and their steps change between
versions. Use the tool's own documentation for details.

- **Rufus.** Select the USB drive and the ZeeOS ISO. If Rufus asks how to write an ISO-hybrid
  image, it offers a choice of write modes. Use the DD image mode if it is offered (the name can
  vary by version), because that writes the image as-is. Neither mode has been tested against
  ZeeOS yet. Start the write and wait for it to finish.
- **Balena Etcher.** Select the ISO, select the USB drive, and flash. Etcher's verification
  step, if it is enabled, reads the drive back and compares it with the image.

## macOS and Linux: dd

On Linux, identify the USB drive first with `lsblk`. Use the whole-device name (for example
`/dev/sdX`), not a partition such as `/dev/sdX1`. Then write the image. Replace the placeholders
with your values. Double-check the target, because `dd` does not ask for confirmation.

```sh
sudo dd if=zeeos-<ver>-x86_64.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

On macOS, unmount the drive first (`diskutil unmountDisk /dev/diskN`), then write to the raw
device (`/dev/rdiskN`) with the same `dd` options. `diskutil list` shows the device names. This
command has not been run by the release gate.

## Boot from the USB drive

1. Shut the PC down, or restart it, with the USB drive plugged in.
2. Open the one-time boot menu. The key depends on the manufacturer and is often F12, F11, F8 or Esc.
3. Choose the USB drive. Pick the entry that says UEFI if the menu lists two versions of the drive.

ZeeOS's boot chain is signed by Microsoft (shim) and by Fedora (GRUB and the kernel). It boots
with Secure Boot on without you enrolling any keys. See the Secure Boot section of
[windows-pc.md](windows-pc.md).

Booting the live session does not install anything to your disk. You can try ZeeOS from the live
session before you decide to install it.
