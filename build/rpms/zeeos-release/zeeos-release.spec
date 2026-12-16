# SPDX-License-Identifier: GPL-3.0-or-later
# ZeeOS release files (ADR-0014 Decision 5, #328). Shaped like Fedora 44's generic-release (one
# system-release provider that conflicts with fedora-release*), with two deliberate differences, both
# recorded in the PR:
#  - the systemd presets and the dnf5 defaults are fedora-release-common 44-19's files, verbatim
#    (zeeos-release-src/, MIT). generic-release 44-0.2 is a pre-GA build whose presets lack
#    plasma-setup, wireplumber, pipewire-pulse, systemd-resolved and more, which would break first boot.
#  - os-release carries the ZeeOS identity strings from the ADR.
# Bump Release when zeeos-release-src/ changes, and rebuild on every Fedora release bump.
%global dist_version 44

Name:           zeeos-release
Version:        1.0
Release:        1.zeeos1%{?dist}
Summary:        ZeeOS release files
License:        MIT
URL:            https://github.com/zeewolf121-rgb/zeeos
Source0:        zeeos-release-src.tar.gz
BuildArch:      noarch

# Exactly one system-release provider may be installed.
Provides:       system-release
Provides:       system-release(%{dist_version})
# dnf5 takes $releasever from this, not from VERSION_ID, so repos and the closure lock stay on 44.
Provides:       system-release(releasever) = %{dist_version}
Conflicts:      system-release
Conflicts:      fedora-release
Conflicts:      fedora-release-common
Conflicts:      fedora-release-identity
Conflicts:      generic-release
Conflicts:      generic-release-common
# Replace Fedora's identity on upgrade instead of letting dnf pull it back.
Obsoletes:      fedora-release < %{dist_version}.999
Obsoletes:      fedora-release-common < %{dist_version}.999
Obsoletes:      fedora-release-identity-basic < %{dist_version}.999
Requires:       fedora-repos(%{dist_version})

%description
ZeeOS release files: /usr/lib/os-release and the /etc release links, the systemd presets that decide
which services are enabled by default, and the dist macros. ZeeOS is built from Fedora %{dist_version}
packages; it is not Fedora and carries no Fedora marks.

%prep
%setup -q -n zeeos-release-src

%build

%install
install -d %{buildroot}%{_prefix}/lib %{buildroot}%{_sysconfdir}
echo "ZeeOS release %{version}" > %{buildroot}%{_prefix}/lib/fedora-release
echo "cpe:/o:zeeos:zeeos:%{version}" > %{buildroot}%{_prefix}/lib/system-release-cpe
ln -s ../usr/lib/fedora-release %{buildroot}%{_sysconfdir}/fedora-release
ln -s ../usr/lib/system-release-cpe %{buildroot}%{_sysconfdir}/system-release-cpe
ln -s fedora-release %{buildroot}%{_sysconfdir}/redhat-release
ln -s fedora-release %{buildroot}%{_sysconfdir}/system-release

cat > %{buildroot}%{_prefix}/lib/os-release <<OSR
NAME="ZeeOS"
ID=zeeos
ID_LIKE=fedora
VERSION="%{version}"
VERSION_ID=%{version}
PRETTY_NAME="ZeeOS %{version}"
PLATFORM_ID="platform:f%{dist_version}"
ANSI_COLOR="0;38;2;61;122;224"
LOGO=zeeos
CPE_NAME="cpe:/o:zeeos:zeeos:%{version}"
HOME_URL="https://github.com/zeewolf121-rgb/zeeos"
BUG_REPORT_URL="https://github.com/zeewolf121-rgb/zeeos/issues"
OSR
ln -s ../usr/lib/os-release %{buildroot}%{_sysconfdir}/os-release

printf '%s\n' '\S' 'Kernel \r on an \m (\l)' '' > %{buildroot}%{_prefix}/lib/issue
printf '%s\n' '\S' 'Kernel \r on an \m (\l)' > %{buildroot}%{_prefix}/lib/issue.net
ln -s ../usr/lib/issue %{buildroot}%{_sysconfdir}/issue
ln -s ../usr/lib/issue.net %{buildroot}%{_sysconfdir}/issue.net
install -d %{buildroot}%{_sysconfdir}/issue.d

install -d %{buildroot}%{_rpmconfigdir}/macros.d
cat > %{buildroot}%{_rpmconfigdir}/macros.d/macros.dist <<MAC
# dist macros.

%%fedora                %{dist_version}
%%dist                %%{?distprefix}.fc%{dist_version}%%{?with_bootstrap:~bootstrap}
%%fc%{dist_version}                1
MAC

install -Dm0644 85-display-manager.preset 90-default.preset 99-default-disable.preset \
  -t %{buildroot}%{_prefix}/lib/systemd/system-preset/
install -Dm0644 90-default-user.preset 99-default-disable.preset \
  -t %{buildroot}%{_prefix}/lib/systemd/user-preset/
install -Dm0644 20-fedora-defaults.conf -t %{buildroot}%{_datadir}/dnf5/libdnf.conf.d/

%check
grep -qx 'NAME="ZeeOS"' %{buildroot}%{_prefix}/lib/os-release
grep -qx 'enable plasma-setup.service' %{buildroot}%{_prefix}/lib/systemd/system-preset/90-default.preset

%files
%license LICENSE
%{_prefix}/lib/os-release
%{_prefix}/lib/fedora-release
%{_prefix}/lib/system-release-cpe
%{_sysconfdir}/os-release
%{_sysconfdir}/fedora-release
%{_sysconfdir}/redhat-release
%{_sysconfdir}/system-release
%{_sysconfdir}/system-release-cpe
%attr(0644,root,root) %{_prefix}/lib/issue
%config(noreplace) %{_sysconfdir}/issue
%attr(0644,root,root) %{_prefix}/lib/issue.net
%config(noreplace) %{_sysconfdir}/issue.net
%dir %{_sysconfdir}/issue.d
%attr(0644,root,root) %{_rpmconfigdir}/macros.d/macros.dist
%dir %{_prefix}/lib/systemd/system-preset/
%{_prefix}/lib/systemd/system-preset/85-display-manager.preset
%{_prefix}/lib/systemd/system-preset/90-default.preset
%{_prefix}/lib/systemd/system-preset/99-default-disable.preset
%dir %{_prefix}/lib/systemd/user-preset/
%{_prefix}/lib/systemd/user-preset/90-default-user.preset
%{_prefix}/lib/systemd/user-preset/99-default-disable.preset
%{_datadir}/dnf5/libdnf.conf.d/20-fedora-defaults.conf

%changelog
* Wed Dec 16 2026 ZeeOS contributors - 1.0-1.zeeos1
- ZeeOS identity (ADR-0014 Decision 5); presets and dnf5 defaults from fedora-release-common 44-19
