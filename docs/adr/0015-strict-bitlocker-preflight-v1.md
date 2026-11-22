# ADR-0015: Strict BitLocker preflight for v1.0

- Status: Proposed
- Date: 2026-11-14
- Deciders: owner (decision 2026-11-12, #356); architect (Claude); reviewer (independent model, ADR process)
- Supersedes: **only one clause of ADR-0003**, the `zee-preflight` row's "and show how to suspend BitLocker". Everything else in ADR-0003 stays, including the Calamares choice, the module list, blocking a resize of a BitLocker volume, and the Fast Startup and dirty-NTFS rules. ADR-0003 itself is not edited, the same way ADR-0011 handled ADR-0003's package part.
- Refs: #356 (owner decision; mode-aware preflight after v1.0), #343 / PR #346 (preflight in the interactive sequence; "touched" known issue), PR #355 (manual gate rows W2-2, W2-3), PR #357 (user guides), MISSION §4 and §14

## Context

ADR-0003 says `zee-preflight` blocks resizing a BitLocker volume and "show[s] how to suspend BitLocker". MISSION §4 says the same ("show steps to suspend it"), and §14 originally tested "BitLocker suspended: dual boot works".

The implementation (`installer/modules/zee-preflight/preflight.py`) is stricter than that wording.
- `BLOCKING` contains both `bitlocker` and `bitlocker-suspended`.
- `refusal()` refuses any **touched** device of a blocking kind, whatever the install mode.
- `touched()` counts every device on each disk that globalstorage `partitions` names. It counts every disk (except the ZEEOS-AUTOINSTALL preset disk) when the plan is empty, when an entry has no device, or when an entry maps to no known disk.

So a suspended volume is refused, and so is erasing a whole BitLocker disk. Writing the manual gate (PR #355) turned up the conflict: the §14 scenario would be refused. On 2026-11-12 the owner decided in #356 that v1.0 ships this strict behaviour, and that a mode-aware check comes after v1.0.

## Options

1. **Strict (as implemented).** Refuse any touched BitLocker volume, active or suspended, and refuse erasing a BitLocker disk. Users fully decrypt first.
2. **Mode-aware now.** Allow alongside into free space next to a suspended volume that is never written, and allow erasing a whole BitLocker disk. Still refuse active BitLocker on anything that would be resized or touched. This needs new code, new tests and a verified "touched" set, all before v1.0.
3. **Hold v1.0** until option 2 lands.

## Decision

**Option 1 for v1.0** (owner, #356).
- `zee-preflight` refuses before any disk write when any touched device is `bitlocker` or `bitlocker-suspended`. That includes *Erase disk* on a BitLocker disk.
- The supported dual-boot path is to turn BitLocker off in Windows and wait until `manage-bde -status` shows `Fully Decrypted`, then install alongside.
- The refusal message must give **decrypt** steps, not suspend steps.
- Option 2 is tracked in #356 for after v1.0, together with verifying which disks count as touched before the exec `partition` job.

## Consequences

- **Installer follow-up (installer-engineer, `/installer`, not in this PR).** On `main`, `preflight.py` `FIX_STEPS` (used for both BitLocker kinds) still says "Suspend BitLocker" and "Install ZeeOS into the free space". Under this ADR that path is refused again. The text must say to turn BitLocker off and wait for `Fully Decrypted`, then Re-scan. `installer/modules/zee-preflight/README.md` and the job's own messages should match. Manual gate rows W2-1 and W2-2 fail until this ships.
- **Specs aligned in this PR:** MISSION §14, phase-6 P6-G, and the manual gate. W2-2 and W2-3 are now required refusals. W2-5 accepts either "disk 2 only" or "refused before any write". User guides were aligned in PR #357.
- **Left as written, for the owner:** MISSION §4 ("show steps to suspend it") and phase-6 P6-8 ("BitLocker suspend", a finished task). This ADR overrides both for v1.0.
- **Users:** Windows 11 enables device encryption by default on many PCs, so many dual-boot users have to decrypt first. Decryption can take hours. It fails closed: nothing is written.
- **Signed boot chain, both architectures:** no change. On x86_64 and aarch64 the chain stays Fedora's Microsoft-signed shim, then signed GRUB, then the signed kernel (ADR-0004). Release signing (ADR-0007) is also unchanged. `preflight.py` has no per-arch code, so the rule is identical on both. The decision only makes the installer refuse in more cases, before any disk or NVRAM write, so it fails closed. A fully decrypted volume has no TPM protector, so nothing ZeeOS writes to NVRAM can trigger a BitLocker recovery prompt.
- **Why strict is the safe v1.0 choice (#356):** preflight is not mode-aware, and the set of touched disks is not yet verified against Calamares' plan timing (#346 known issues). Allowing suspended volumes before both are fixed could let an install proceed on a disk that holds an encrypted Windows volume.

## What would flip this decision

- The mode-aware preflight in #356 lands with tests, and a verified "touched" set before the exec `partition` job. A new ADR then supersedes this one.
- Real-hardware evidence that strict refusal blocks a common v1.0 install path the owner wants supported.
