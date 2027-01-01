#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUNDLE_DIR="$PROJECT_DIR/build/linux/x64/release/bundle"
DIST_DIR="$PROJECT_DIR/dist"

command -v rpmbuild >/dev/null 2>&1 || {
  echo "ERROR: falta rpmbuild (instálalo con: sudo apt install rpm)" >&2
  exit 1
}

RAW_VERSION="$(grep -E '^version:' "$PROJECT_DIR/pubspec.yaml" | head -n 1 | awk '{print $2}')"
VERSION="${RAW_VERSION%%+*}"
VERSION="${VERSION:-1.0.0}"

ARCH="x86_64"
PKG_NAME="netradar"
OUT_RPM="$DIST_DIR/${PKG_NAME}-${VERSION}-1.${ARCH}.rpm"

if [[ "${1:-}" == "--build" ]] || [ ! -x "$BUNDLE_DIR/net_radar" ]; then
  echo "Compilando binario release de NetRadar..."
  (cd "$PROJECT_DIR" && flutter build linux --release)
fi

if [ ! -x "$BUNDLE_DIR/net_radar" ]; then
  echo "Error: no se encontró $BUNDLE_DIR/net_radar" >&2
  exit 1
fi

echo "Empaquetando NetRadar ${VERSION} (${ARCH} RPM)..."
TOPDIR="$(mktemp -d)"
trap 'rm -rf "$TOPDIR"' EXIT
mkdir -p "$TOPDIR"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS} "$DIST_DIR"

STAGE_DIR="$TOPDIR/stage"
mkdir -p \
  "$STAGE_DIR/opt/netradar" \
  "$STAGE_DIR/usr/bin" \
  "$STAGE_DIR/usr/share/applications" \
  "$STAGE_DIR/usr/share/doc/netradar" \
  "$STAGE_DIR/usr/share/icons/hicolor/256x256/apps" \
  "$STAGE_DIR/usr/share/icons/hicolor/512x512/apps"

cp -a "$BUNDLE_DIR/." "$STAGE_DIR/opt/netradar/"
chmod 755 "$STAGE_DIR/opt/netradar/net_radar"
ln -s "/opt/netradar/net_radar" "$STAGE_DIR/usr/bin/netradar"

cp "$SCRIPT_DIR/runner/resources/app_icon.png" \
   "$STAGE_DIR/usr/share/icons/hicolor/256x256/apps/com.netradar.net_radar.png"
if [ -f "$PROJECT_DIR/assets/icon/net_radar_icon.png" ]; then
  cp "$PROJECT_DIR/assets/icon/net_radar_icon.png" \
     "$STAGE_DIR/usr/share/icons/hicolor/512x512/apps/com.netradar.net_radar.png"
fi

for doc in LICENSE README.md; do
  if [ -f "$PROJECT_DIR/$doc" ]; then
    cp "$PROJECT_DIR/$doc" "$STAGE_DIR/usr/share/doc/netradar/$doc"
    chmod 644 "$STAGE_DIR/usr/share/doc/netradar/$doc"
  fi
done

cat > "$STAGE_DIR/usr/share/applications/com.netradar.net_radar.desktop" <<'EOF'
[Desktop Entry]
Version=1.0
Type=Application
Name=NetRadar
GenericName=Monitor de Red Local
Comment=Radar interactivo de dispositivos en red local con alertas Telegram/SMTP y control SSH
Exec=/opt/netradar/net_radar
Icon=com.netradar.net_radar
Terminal=false
Categories=Network;Monitor;Security;
StartupWMClass=com.netradar.net_radar
Keywords=wifi;network;radar;lan;monitor;security;ssh;
EOF
chmod 644 "$STAGE_DIR/usr/share/applications/com.netradar.net_radar.desktop"

SPEC="$TOPDIR/SPECS/${PKG_NAME}.spec"
# AutoReqProv: no evita falsas dependencias de las librerías embebidas de Flutter.
# __os_install_post vacío evita que brp-strip dañe el snapshot AOT libapp.so de Dart.
cat > "$SPEC" <<SPEC
%define debug_package %{nil}
%define __os_install_post %{nil}
%define _build_id_links none

Name:           ${PKG_NAME}
Version:        ${VERSION}
Release:        1
Summary:        Monitor de red local con radar interactivo, alertas y control SSH
License:        GPL-3.0-only
URL:            https://cucusoftware.com/netradar/
AutoReqProv:    no
Requires:       gtk3, libayatana-appindicator-gtk3, libnotify, iproute, iputils, openssh-clients, libstdc++
Recommends:     avahi-tools

%description
NetRadar es una aplicación de escritorio para Linux que monitoriza dispositivos
conectados a tu red local (Wi-Fi y Ethernet) con un radar interactivo a 60 FPS,
detección de intrusos y rotación de MAC, alertas por Telegram, SMTP y escritorio,
y gestión remota SSH para equipos Linux.

%install
rm -rf %{buildroot}
mkdir -p %{buildroot}
cp -a "${STAGE_DIR}/." %{buildroot}/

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

%files
/opt/netradar
/usr/bin/netradar
/usr/share/applications/com.netradar.net_radar.desktop
/usr/share/doc/netradar
/usr/share/icons/hicolor/256x256/apps/com.netradar.net_radar.png
/usr/share/icons/hicolor/512x512/apps/com.netradar.net_radar.png
SPEC

rpmbuild -bb \
  --define "_rpmformat 4" \
  --define "_buildhost cucusoftware" \
  --target "$ARCH" \
  --define "_topdir $TOPDIR" \
  "$SPEC" >/dev/null

BUILT="$(find "$TOPDIR/RPMS" -name '*.rpm' | head -n 1)"
cp -f "$BUILT" "$OUT_RPM"

echo ""
echo "Paquete RPM generado correctamente: $OUT_RPM"
echo "Instalar con: sudo dnf install \"$OUT_RPM\""
