#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUNDLE_DIR="$PROJECT_DIR/build/linux/x64/release/bundle"
DIST_DIR="$PROJECT_DIR/dist"

# Extract semantic version from pubspec.yaml (strip +build suffix for Debian version)
RAW_VERSION="$(grep -E '^version:' "$PROJECT_DIR/pubspec.yaml" | head -n 1 | awk '{print $2}')"
VERSION="${RAW_VERSION%%+*}"
VERSION="${VERSION:-1.0.0}"

ARCH="amd64"
PKG_NAME="netradar"
STAGE_DIR="$PROJECT_DIR/build/deb_stage/${PKG_NAME}_${VERSION}_${ARCH}"
OUT_DEB="$DIST_DIR/${PKG_NAME}_${VERSION}_${ARCH}.deb"

if [[ "${1:-}" == "--build" ]] || [ ! -x "$BUNDLE_DIR/net_radar" ]; then
  echo "Compilando binario release de NetRadar..."
  (cd "$PROJECT_DIR" && flutter build linux --release)
fi

if [ ! -x "$BUNDLE_DIR/net_radar" ]; then
  echo "Error: no se encontró $BUNDLE_DIR/net_radar"
  exit 1
fi

echo "Empaquetando NetRadar $VERSION ($ARCH)..."
rm -rf "$STAGE_DIR"
mkdir -p \
  "$STAGE_DIR/DEBIAN" \
  "$STAGE_DIR/opt/netradar" \
  "$STAGE_DIR/usr/bin" \
  "$STAGE_DIR/usr/share/applications" \
  "$STAGE_DIR/usr/share/doc/netradar" \
  "$STAGE_DIR/usr/share/icons/hicolor/256x256/apps" \
  "$STAGE_DIR/usr/share/icons/hicolor/512x512/apps" \
  "$DIST_DIR"

# Copy release bundle cleanly into /opt/netradar
cp -a "$BUNDLE_DIR/." "$STAGE_DIR/opt/netradar/"
chmod 755 "$STAGE_DIR/opt/netradar/net_radar"

# Global launcher symlink in /usr/bin/netradar
ln -s "/opt/netradar/net_radar" "$STAGE_DIR/usr/bin/netradar"

# Application icons
cp "$SCRIPT_DIR/runner/resources/app_icon.png" \
   "$STAGE_DIR/usr/share/icons/hicolor/256x256/apps/com.netradar.net_radar.png"
if [ -f "$PROJECT_DIR/assets/icon/net_radar_icon.png" ]; then
  cp "$PROJECT_DIR/assets/icon/net_radar_icon.png" \
     "$STAGE_DIR/usr/share/icons/hicolor/512x512/apps/com.netradar.net_radar.png"
fi

# Documentation and GPLv3 license
for doc in LICENSE README.md; do
  if [ -f "$PROJECT_DIR/$doc" ]; then
    cp "$PROJECT_DIR/$doc" "$STAGE_DIR/usr/share/doc/netradar/$doc"
    chmod 644 "$STAGE_DIR/usr/share/doc/netradar/$doc"
  fi
done

# System .desktop entry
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

INSTALLED_SIZE="$(du -sk "$STAGE_DIR" | awk '{print $1}')"

# Debian control metadata
cat > "$STAGE_DIR/DEBIAN/control" <<EOF
Package: $PKG_NAME
Version: $VERSION
Section: net
Priority: optional
Architecture: $ARCH
Installed-Size: $INSTALLED_SIZE
Depends: libgtk-3-0t64 | libgtk-3-0, libayatana-appindicator3-1, libnotify-bin, iproute2, iputils-ping, openssh-client
Recommends: avahi-utils
Maintainer: CucuSoftware <packages@cucusoftware.com>
Homepage: https://cucusoftware.com/netradar/
Description: Monitor de red local con radar interactivo, alertas y control SSH
 NetRadar es una aplicación de escritorio para Ubuntu/Linux que monitoriza
 dispositivos conectados a tu red local (Wi-Fi y Ethernet) con un radar
 interactivo en tiempo real, detección de intrusos y rotación de MAC,
 alertas por Telegram, SMTP y escritorio, y gestión remota SSH para equipos Linux.
EOF

cat > "$STAGE_DIR/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
exit 0
EOF

cat > "$STAGE_DIR/DEBIAN/postrm" <<'EOF'
#!/bin/sh
set -e
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
exit 0
EOF

chmod 755 "$STAGE_DIR/DEBIAN/postinst" "$STAGE_DIR/DEBIAN/postrm"

dpkg-deb --root-owner-group --build "$STAGE_DIR" "$OUT_DEB"
rm -rf "$STAGE_DIR"

echo ""
echo "Paquete generado correctamente: $OUT_DEB"
echo "Instalar con: sudo apt install \"$OUT_DEB\""
