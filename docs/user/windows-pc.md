# Install ZeeOS on a Windows PC

This guide covers an x86_64 PC with UEFI firmware. It describes two installs:

- **Dual boot:** ZeeOS is installed next to Windows, and a boot menu lets you pick either.
- **Erase disk:** ZeeOS replaces Windows and everything else on the disk.

Read the warnings below before you start. They are not optional.

## Before you start

- **Back up your files.** Installing alongside Windows writes to the partition table, and a wrong
  choice in the installer can erase a whole disk. The installer's "I have a backup" confirmation is
  not in the interactive install yet, so you have to make the backup yourself. Copy anything you
  cannot replace to another drive or a cloud service, and check that the copy opens.
- **BitLocker: fully decrypt the drive first. Suspending it is not enough.** If the Windows drive is
  encrypted with BitLocker, turn BitLocker off and wait until Windows reports the drive as fully
  decrypted. Steps are in section 2 below. Save your BitLocker recovery key somewhere other than this
  PC before you start.
  - In v1.0 the installer refuses any disk that holds a BitLocker volume the install would touch.
    That includes a volume with protection suspended. Erasing a whole disk that holds a BitLocker
    volume is also refused. To proceed, turn BitLocker off, or wipe the disk first.
  - A check that allows suspended volumes is planned for after v1.0 (#356). Do not rely on it for
    v1.0.
  - The interactive installer does not run this check yet (#346 is not merged). Until it does, the
    installer will not stop you. The steps in this guide still apply.
- **Fast Startup.** Turn Fast Startup off and shut Windows down fully before you install. A
  hibernated Windows partition holds a memory image. If ZeeOS resizes it, Windows can resume from a
  stale image and lose data. The interactive installer does not detect this yet either.
- **Dirty NTFS.** If Windows did not shut down cleanly, the Windows drive can be marked dirty. Run
  `chkdsk /f` as section 2 describes before you resize it.
- **Erase disk deletes Windows.** Choosing that option removes every partition on the disk. Use it
  only on a disk you are prepared to lose.
- **Secure Boot can stay on.** You do not need to turn it off. Details are in section 4.

## 1. Get the image and a USB drive

1. Verify the ISO. See [verify-download.md](verify-download.md) for the steps. Do not skip this.
2. Write the ISO to a USB drive. See [usb-media.md](usb-media.md).

## 2. Prepare Windows

Do these in Windows, while it is running normally.

1. **Turn off Fast Startup.** Open Control Panel > Power Options > Choose what the power buttons do >
   Change settings that are currently unavailable > clear "Turn on fast startup" > Save changes.
2. **Shut down fully.** Open Command Prompt and run `shutdown /s /t 0`. Do not use Restart.
3. **Check for a dirty drive, if needed.** Open Command Prompt as administrator and run
   `chkdsk /f C:`, using the letter of the Windows drive. For the Windows system drive, answer Y
   and restart, so the check runs before Windows starts. Then shut down fully again.
4. **If the drive is BitLocker-encrypted, decrypt it fully. Suspending is not enough.**
   1. Save the recovery key. Use Settings > Privacy & security > Device encryption, or Control Panel >
      BitLocker Drive Encryption > Back up your recovery key. Keep the key off this computer, on paper
      or on another device.
   2. Turn BitLocker off. Use Control Panel > BitLocker Drive Encryption > Turn off BitLocker, or, in an
      administrator Command Prompt, run `manage-bde -off C:` with the letter of the Windows drive.
   3. Wait for decryption to finish. It runs in the background and can take a long time. Run
      `manage-bde -status C:` until it shows `Fully Decrypted` (as the conversion status). Do not
      continue until it does.
   4. Keep BitLocker off until ZeeOS is installed. If the drive is encrypted when you start the
      installer, the v1.0 installer refuses it.
5. **Make room.** Only after step 4 is done, open Disk Management, right-click the Windows volume, and
   choose Shrink Volume. Leave at least 22 GiB of free space. The layout in
   `installer/calamares/modules/partition.conf` needs a 2 GiB `/boot` and a root partition of at least
   20 GiB, and the existing EFI partition is reused.
6. **Shut down fully** again.

## 3. Install

1. Plug in the USB drive and start the PC from it. Use the one-time boot menu (see
   [usb-media.md](usb-media.md)).
2. In the live session, start the Calamares installer from the desktop.
3. Work through the pages:
   - **Welcome, locale, keyboard.** The installer is English only (ADR-0009).
   - **Partition.** Choose one of:
     - *Install alongside*, to install into the free space you made in section 2. Use it only after
       BitLocker is fully decrypted. In v1.0 the installer refuses a disk that still has a BitLocker
       volume, whether protection is on or suspended.
     - *Erase disk*, to replace Windows. This deletes everything on the selected disk. In v1.0 the
       installer also refuses this if the selected disk holds a BitLocker volume. Turn BitLocker off,
       or wipe the disk first, before you start the installer.
     - *Manual*, for an advanced layout. ZeeOS uses btrfs for `/`, with an ext4 `/boot`.
     The LUKS2 option encrypts the ZeeOS root. You then type the passphrase every time the
     system starts. Losing it means losing the data.
   - **Users.** Create your user. ZeeOS has no default password.
   - **Summary.** This is Calamares' stock summary page. Read the list of changes before you
     choose Install. The interactive install does not force a backup checkbox here.
4. Wait for the install to finish, then restart and remove the USB drive.

What the installer does to the disk, as implemented in `installer/`:

- It reuses the existing EFI system partition (ESP) and does not format it. The CI install test
  checks that the Windows files and the ESP files are unchanged after an alongside install.
- Before it writes to the ESP, it saves a copy of the ESP as a tar file in `/var/lib/zeeos/` on the
  new system. That copy is on the same disk, so it does not protect you if the disk fails.
- It copies Fedora's signed boot files into `EFI\fedora\` on the ESP. It does not write to
  `EFI\Microsoft\`.
- It adds a ZeeOS entry to the firmware boot order and puts it first. Windows Boot Manager stays in
  the list. The installer checks that the existing entries are still there after it writes.

## 4. Boot menu and Secure Boot

After installation, GRUB shows a menu with ZeeOS and Windows. ZeeOS is the default and the menu waits
5 seconds. Choose Windows once to check that it still starts. Windows entries come from os-prober,
and a static Windows entry is added when `bootmgfw.efi` is on the ESP.

ZeeOS boots with Secure Boot on. The chain is Microsoft-signed shim, then Fedora-signed GRUB and
kernel. ZeeOS does not ship its own signed boot files, so you do not enroll keys for a normal install.
If you later install a driver module that is not signed by Fedora, such as an NVIDIA or VirtualBox
host module, you need to enroll a Machine Owner Key (MOK). The steps are in
[security/SECURE-BOOT.md](../../security/SECURE-BOOT.md). Do not turn off Secure Boot to make a module
load.

Secure Boot on physical PCs has not been tested. CI tests it in QEMU with OVMF firmware. If the PC
refuses to start ZeeOS with Secure Boot on, report it, and include the output of `mokutil --sb-state`
run in the ZeeOS live session.

## 5. After the install

1. In Windows, check that it starts and that your files are there.
2. If you turned BitLocker off before the install, the Windows drive stays unencrypted until you turn
   it on again. Turning BitLocker back on after a dual-boot install is not tested. If you do, keep the
   recovery key somewhere safe, and enter it if Windows asks for it at the next start.
3. Windows Update after a dual-boot install has not been tested. Check that it works before you rely
   on it.

## Known issues

- **The interactive installer does not run ZeeOS's BitLocker, Fast Startup or dirty-NTFS checks yet.**
  These checks are wired only into the unattended CI install. The image's `settings.conf` does not
  list `zee-preflight` (#346). Until that changes, the installer will not refuse a BitLocker drive,
  even though v1.0 is planned to. Follow section 2 by hand.
- **BitLocker refusal is strict in v1.0.** A suspended BitLocker volume is refused too. A mode-aware
  check that allows suspended volumes is planned after v1.0 (#356).
- **No backup confirmation.** The interactive install shows Calamares' stock summary page. The
  ZeeOS page that requires a backup confirmation (`zee-summary`) is not built into the image yet.
- **The ESP copy is on the same disk** (see section 3).
- **Not tested on physical PCs.** The release gate (MISSION §14) has not run.
- **Windows Update and BitLocker after dual boot** are not verified.
- **Not yet covered:** the first-run wizard. See [first-run-wizard.md](first-run-wizard.md).
