#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN_PATH="$PROJECT_DIR/build/linux/x64/release/bundle/net_radar"
ICON_SRC="$SCRIPT_DIR/runner/resources/app_icon.png"

if [ ! -x "$BIN_PATH" ]; then
  echo "No se encontró el binario compilado en: $BIN_PATH"
  echo "Ejecuta primero: flutter build linux --release"
  exit 1
fi

ICON_DEST_DIR="$HOME/.local/share/icons/hicolor/256x256/apps"
DESKTOP_DEST_DIR="$HOME/.local/share/applications"

mkdir -p "$ICON_DEST_DIR" "$DESKTOP_DEST_DIR"
cp "$ICON_SRC" "$ICON_DEST_DIR/com.netradar.net_radar.png"

cat > "$DESKTOP_DEST_DIR/com.netradar.net_radar.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=NetRadar
GenericName=Monitor de Red Local
Comment=Radar interactivo de dispositivos en red local con alertas Telegram y SMTP
Exec=$BIN_PATH
Icon=com.netradar.net_radar
Terminal=false
Categories=Network;System;Monitor;Security;
StartupWMClass=com.netradar.net_radar
Keywords=wifi;network;radar;lan;monitor;security;
EOF

chmod +x "$DESKTOP_DEST_DIR/com.netradar.net_radar.desktop"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$DESKTOP_DEST_DIR" || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true

echo "NetRadar instalado en el menú de aplicaciones de Ubuntu."
