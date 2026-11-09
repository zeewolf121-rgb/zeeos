# SPDX-License-Identifier: GPL-3.0-or-later
# zee-summary Calamares viewmodule (P4-6, #178), compiled against the ZeeOS calamares rebuild (#348).
# Built by `make rpms` right after calamares (build/rpms/build.sh); Source0 is a deterministic tar of
# installer/modules/zee-summary. Bump Release when that directory changes, so the lock moves with it.
%global cala_evr 3.3.14-5.zeeos1%{?dist}
%global moddir %{_prefix}/lib/calamares/modules/zee-summary

Name:           zeeos-calamares-zee-summary
Version:        1.0
Release:        1.zeeos1%{?dist}
Summary:        ZeeOS install summary page for Calamares
License:        GPL-3.0-or-later
URL:            https://github.com/zeewolf121-rgb/zeeos
Source0:        zee-summary.tar.gz

BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  ninja-build
BuildRequires:  qt6-qtbase-devel
BuildRequires:  qt6-qtdeclarative-devel
BuildRequires:  kf6-kcoreaddons-devel
# Exact ZeeOS rebuild: Fedora's calamares-devel is a different build and would link a different ABI.
BuildRequires:  calamares-devel = %{cala_evr}
Requires:       calamares-libs%{?_isa} = %{cala_evr}

%description
View module for Calamares showing the per-disk list of planned changes and the mandatory backup
checkbox. Read-only: it queues no jobs. Installed next to its module.desc in
/usr/lib/calamares/modules/zee-summary/.

%prep
%autosetup -n zee-summary

%build
%cmake
%cmake_build

%check
%ctest

%install
%cmake_install
# calamares_add_plugin installs under CMAKE_INSTALL_LIBDIR (lib64); ZeeOS puts viewmodules in
# /usr/lib/calamares/modules (settings.conf modules-search). Move it there, exactly one directory.
src="$(find %{buildroot} -type d -path '*/calamares/modules/zee-summary')"
test "$(printf '%s\n' "$src" | grep -c .)" = 1
if test "$src" != "%{buildroot}%{moddir}"; then
  install -d %{buildroot}%{_prefix}/lib/calamares/modules
  mv "$src" %{buildroot}%{moddir}
  rmdir -p --ignore-fail-on-non-empty "$(dirname "$src")" || :
fi
test -f %{buildroot}%{moddir}/module.desc || install -m 0644 module.desc %{buildroot}%{moddir}/module.desc
# A silent miss (find_package(Calamares QUIET) falls back to the test only) must fail the build.
test -f %{buildroot}%{moddir}/libcalamares_viewmodule_zee-summary.so

%files
%dir %{_prefix}/lib/calamares
%dir %{_prefix}/lib/calamares/modules
%dir %{moddir}
%{moddir}/module.desc
%{moddir}/libcalamares_viewmodule_zee-summary.so

%changelog
* Mon Nov 09 2026 Ziryab <zeewolf121@gmail.com> - 1.0-1.zeeos1
- First build: compile zee-summary into the image (#348)
