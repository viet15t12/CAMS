%global debug_package %{nil}
%global _build_id_links none

Name:           cams
Version:        %{cams_version}
Release:        1%{?dist}
Summary:        Centralized network device management and automation
License:        MIT
URL:            https://github.com/viet15t12/CAMS
BuildArch:      x86_64
AutoReqProv:    no

Requires:       libX11
Requires:       libX11-xcb
Requires:       libXext
Requires:       libxcb
Requires:       libxkbcommon
Requires:       libxkbcommon-x11
Requires:       libwayland-client
Requires:       libwayland-cursor
Requires:       xcb-util
Requires:       xcb-util-cursor
Requires:       xcb-util-image
Requires:       xcb-util-keysyms
Requires:       xcb-util-renderutil
Requires:       xcb-util-wm

%description
CAMS is a PyQt6/QML desktop application for centralized network device
management, configuration workflows, Syslog monitoring, and automation.

%install
rm -rf %{buildroot}
mkdir -p %{buildroot}/opt/cams
mkdir -p %{buildroot}/usr/bin
mkdir -p %{buildroot}/usr/share/applications
mkdir -p %{buildroot}/usr/share/icons/hicolor/scalable/apps
mkdir -p %{buildroot}/usr/share/icons/hicolor/256x256/apps

cp -a %{cams_dist_dir}/. %{buildroot}/opt/cams/

cat > %{buildroot}/usr/bin/cams <<'EOF'
#!/usr/bin/env sh
set -eu
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
export CAMS_DATA_DIR="${CAMS_DATA_DIR:-$data_home/cams/data}"
mkdir -p "$CAMS_DATA_DIR"
export PATH="/opt/cams/_internal/bin:$PATH"
exec /opt/cams/CAMS "$@"
EOF
chmod 0755 %{buildroot}/usr/bin/cams

cat > %{_builddir}/cams.files <<'EOF'
/opt/cams
/usr/bin/cams
/usr/share/applications/cams.desktop
/usr/share/icons/hicolor/scalable/apps/cams.svg
/usr/share/icons/hicolor/256x256/apps/cams.png
EOF

if [ -x %{buildroot}/opt/cams/_internal/bin/cams-automation ]; then
    ln -sfn /opt/cams/_internal/bin/cams-automation %{buildroot}/usr/bin/cams-automation
    ln -sfn /opt/cams/_internal/bin/cams-automation %{buildroot}/usr/bin/gocore
    echo "/usr/bin/cams-automation" >> %{_builddir}/cams.files
    echo "/usr/bin/gocore" >> %{_builddir}/cams.files
fi
if [ -x %{buildroot}/opt/cams/_internal/bin/cams-terminal ]; then
    ln -sfn /opt/cams/_internal/bin/cams-terminal %{buildroot}/usr/bin/cams-terminal
    echo "/usr/bin/cams-terminal" >> %{_builddir}/cams.files
fi

install -m 0644 %{cams_source_dir}/packaging/linux/cams.desktop %{buildroot}/usr/share/applications/cams.desktop
install -m 0644 %{cams_source_dir}/UI/resources/brand/logo.svg %{buildroot}/usr/share/icons/hicolor/scalable/apps/cams.svg
install -m 0644 %{cams_source_dir}/UI/resources/brand/logo.png %{buildroot}/usr/share/icons/hicolor/256x256/apps/cams.png

%post
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi

%postun
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi

%files -f %{_builddir}/cams.files
