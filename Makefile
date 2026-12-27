# SPDX-License-Identifier: GPL-3.0-or-later
ARCH ?= x86_64
# EDITION=security builds the ZeeOS Security edition (ADR-0017) for iso and utm-disk.
EDITION ?= main
SECUREBOOT ?= on
# The ISO that `make iso ARCH=…` writes; override with ISO=<path>.
ISO ?= $(firstword $(wildcard out/$(ARCH)$(if $(filter security,$(EDITION)),-security)/image/*.iso))
.PHONY: iso iso-host utm-disk pin-container pin-packages rpms rpms-source-lock test-build reproducible boot-test lint
iso:
	ZEEOS_EDITION=$(EDITION) build/container/run.sh $(ARCH)
# The raw oem disk for the UTM bundle (P5-5, ADR-0002: kiwi-ng, one description). aarch64 only.
# Writes out/$(ARCH)-oem/image/*.raw. Same pinning rules as `make iso`.
utm-disk:
	@[ "$(ARCH)" = aarch64 ] || { echo "make utm-disk is aarch64 only (ARCH=$(ARCH))" >&2; exit 2; }
	ZEEOS_EDITION=$(EDITION) ZEEOS_PROFILE=oem build/container/run.sh $(ARCH)
iso-host:
	ZEEOS_EDITION=$(EDITION) build/build-iso.sh $(ARCH)
pin-container:
	build/container/pin.sh
# Refresh build/arch/$(ARCH)/packages.lock (resolve in the build container, publish the closure repo).
# Needs network and `podman login ghcr.io` with packages: write. PUBLISH=0 resolves only.
# HOLD=1 keeps every version in the current lock and only adds new packages (build/pin/hold.sh, resolve.sh).
pin-packages:
	$(if $(HOLD),build/pin/hold.sh $(ARCH))
	ZEEOS_PIN_HOLD=$(if $(HOLD),1,0) ZEEOS_UNPINNED=1 ZEEOS_ENTRY=build/pin/resolve.sh build/container/run.sh $(ARCH)
	$(if $(filter 0,$(PUBLISH)),,build/pin/publish.sh $(ARCH))
# ZeeOS rebuilds of Fedora SRPMs (ADR-0011): native per arch, in the digest-pinned tools image.
# Writes out/$(ARCH)/zeeos/ and build/arch/$(ARCH)/rpms-buildroot/. RPM=<name> builds one package.
# Blocked (not skipped) while build/arch/$(ARCH)/tools-image.lock or a source.lock hash is empty.
rpms:
	ZEEOS_RPMS_ONLY=$(RPM) ZEEOS_ENTRY=build/rpms/build.sh build/container/run.sh $(ARCH)
# Record a Fedora SRPM's sha256 in build/rpms/$(RPM)/source.lock from a signature-checked download.
rpms-source-lock:
	ZEEOS_RPMS_ONLY=$(RPM) ZEEOS_ENTRY=build/rpms/lock-source.sh build/container/run.sh $(ARCH)
test-build:
	bash build/tests/zeeos-closure-test.sh
	bash build/tests/calamares-modules-guard-test.sh
reproducible:
	build/check-reproducible.sh $(ARCH)
boot-test:
	ARCH=$(ARCH) SECUREBOOT=$(SECUREBOOT) $(if $(ISO),ISO=$(ISO)) $(if $(OUT),OUT=$(OUT)) vm/boot-test.sh
lint:
	shellcheck -x scripts/*.sh scripts/autopilot/*.sh build/*.sh build/common/*.sh build/container/*.sh build/pin/*.sh build/rpms/*.sh build/tests/*.sh security/*.sh
	yamllint -d relaxed .github
	actionlint
	reuse lint
	scripts/sync-agent-docs.sh --check
	scripts/autopilot/selftest.sh
	bash build/tests/zeeos-closure-test.sh
	bash build/tests/calamares-modules-guard-test.sh
	@for d in installer/modules/*/tests installer/tools/tests; do \
	  if [ -d "$$d" ]; then python3 -m unittest discover -s "$$d" || exit 1; fi; \
	done
	@if [ -f installer/tools/zee-plan.py ]; then python3 installer/tools/zee-plan.py --mode alongside --luks >/dev/null || exit 1; fi
