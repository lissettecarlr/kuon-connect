#!/usr/bin/env bash
set -euo pipefail
version=${1:?version required}
pkg=build/deb
mkdir -p "$pkg/DEBIAN" "$pkg/usr/share/applications" dist
cat > "$pkg/DEBIAN/control" <<EOF
Package: kuon-connect
Version: $version
Architecture: amd64
Maintainer: Kuon Connect <16299917+lissettecarlr@users.noreply.github.com>
Depends: python3, python3-gi, gir1.2-gtk-3.0, pkexec, openconnect, vpnc-scripts, iproute2
Description: Kuon Connect desktop VPN client for AnyConnect gateways
EOF
install -Dm755 ubuntu/kuon-connect "$pkg/usr/bin/kuon-connect"
install -Dm755 ubuntu/tunnel "$pkg/usr/lib/kuon-connect/tunnel"
install -Dm755 build/ubuntu-native/openconnect "$pkg/usr/lib/kuon-connect/openconnect"
install -Dm644 build/ubuntu-native/COPYING.LGPL "$pkg/usr/share/doc/kuon-connect/OpenConnect-LGPL.txt"
install -Dm644 LICENSE "$pkg/usr/share/doc/kuon-connect/copyright"
install -Dm644 native/kuon.png "$pkg/usr/share/icons/hicolor/256x256/apps/kuon-connect.png"
cat > "$pkg/usr/share/applications/kuon-connect.desktop" <<EOF
[Desktop Entry]
Name=Kuon Connect
Type=Application
Exec=kuon-connect
Icon=kuon-connect
Terminal=false
Categories=Network;GTK;
EOF
dpkg-deb --root-owner-group --build "$pkg" "dist/KuonConnect-$version-ubuntu-amd64.deb"
