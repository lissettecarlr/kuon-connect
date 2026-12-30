#!/usr/bin/env bash
# Download the exact OpenConnect sources and apply the reviewed origin policy.
set -euo pipefail
root=$PWD
dest=${1:?absolute destination required}
mkdir -p "$dest"
curl --retry 3 -fsSL https://www.infradead.org/openconnect/download/openconnect-9.21.tar.gz -o "$dest/openconnect-9.21.tar.gz"
echo "5b32369467db6e5f317aa1ed12cfcbb81ed00bdbc765450b6bfcbdc300944a58  $dest/openconnect-9.21.tar.gz" | sha256sum -c -
tar -xf "$dest/openconnect-9.21.tar.gz" -C "$dest"
patch --batch --fuzz=0 -d "$dest/openconnect-9.21" -p1 < "$root/patches/openconnect-9.21-same-origin.patch"
cp "$root/patches/openconnect-9.21-same-origin.patch" "$dest/"
