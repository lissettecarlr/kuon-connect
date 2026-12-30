#!/usr/bin/env bash
set -euo pipefail
root=$PWD
dest=$PWD/build/ubuntu-native
mkdir -p "$dest"
work=$(mktemp -d)
bash tool/openconnect-source.sh "$work"
cd "$work/openconnect-9.21"
./configure --with-gnutls --without-openssl --disable-shared --enable-static \
  --disable-docs --disable-nls --without-gssapi --without-libproxy --without-stoken \
  --without-libpcsclite --without-libpskc --with-vpnc-script=/usr/share/vpnc-scripts/vpnc-script
make -j"$(nproc)" openconnect
strip openconnect
cp openconnect "$dest/"
mkdir -p "$dest/sources"
cp "$work/openconnect-9.21.tar.gz" "$work/openconnect-9.21-same-origin.patch" "$dest/sources/"
cp COPYING.LGPL "$dest/"
ldd "$dest/openconnect"
"$dest/openconnect" --version
