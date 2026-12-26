# Architecture Decision Records

| ADR | Title | Status |
|---|---|---|
| [0001](0001-base-distro.md) | Base distribution: Fedora | Accepted |
| [0002](0002-build-tool.md) | Build tool: kiwi-ng | Accepted |
| [0003](0003-installer.md) | Installer: Calamares | Accepted |
| [0004](0004-bootloader.md) | Bootloader: GRUB 2 via signed shim | Accepted |
| [0005](0005-desktop-route.md) | Desktop: Plasma 6 / KWin (v1) | Accepted |
| [0006](0006-licensing.md) | Licensing: GPL-3.0+, CC-BY-SA-4.0, OFL; name/logo reserved | Accepted |
| [0007](0007-release-signing.md) | Release signing: minisign | Accepted |
| [0008](0008-package-pinning.md) | Package pinning: per-arch closure lock + GHCR closure repo | Accepted |
| [0009](0009-english-only-language-scope.md) | Language scope: English only (Arabic/RTL requirement dropped) | Proposed |
| [0011](0011-installer-package-wayland-only.md) | Installer package: ZeeOS rebuild of Fedora's Calamares without setxkbmap (supersedes ADR-0003's package part) | Proposed |
| [0012](0012-hardening-defaults.md) | Hardening defaults: firewalld, no sshd, security-only dnf5 automatic, SELinux enforcing | Accepted |
| [0013](0013-bounded-autonomous-development.md) | Bounded Codex-led autonomous development | Accepted |
| [0014](0014-first-run-wizard-and-os-identity.md) | First-run wizard (QML on the `qml` runtime, per-user first login) and OS identity (`zeeos-release`) | Proposed |
| [0015](0015-strict-bitlocker-preflight-v1.md) | Strict BitLocker preflight for v1.0: any touched BitLocker volume, active or suspended, refuses (supersedes one clause of ADR-0003, #356) | Proposed |
| [0016](0016-security-tools-and-agent-bridge.md) | Security tooling: Kali via Distrobox, native Fedora tools, scoped AI agent bridge (`zeeos-sec-mcp`) | Accepted; package placement amended by ADR-0017 |
| [0017](0017-security-edition.md) | ZeeOS Security edition: offensive tools, rogue-AI-agent containment (`zeeos-agent`), incident response (`zeeos-ir`) | Proposed |

New ADRs: copy `template.md`, use the next number, and open a PR labeled `decision`. An ADR becomes **Accepted** when its PR merges after an independent model reviews the exact head, with all review threads resolved and existing required GitHub approvals/checks satisfied; no separate owner approval is needed. The owner can still reject one by closing the PR or superseding the ADR.
