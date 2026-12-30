#!/usr/bin/env bash
# Run in the MSYS2 MINGW64 environment. Collect only DLLs required by
# the built OpenConnect library plus their exact MSYS2 source packages.
set -euo pipefail
root=$PWD
dest=$root/build/windows-native
sources=$root/build/windows-sources
work=$(mktemp -d)
mkdir -p "$dest" "$sources"
bash tool/openconnect-source.sh "$work"
cp "$work/openconnect-9.21.tar.gz" "$work"/*.patch "$sources/"
cd "$work/openconnect-9.21"
./configure --host=x86_64-w64-mingw32 --with-gnutls --without-openssl \
    --enable-shared --disable-static --disable-nsis-installer --disable-docs --disable-nls \
    --without-gssapi --without-libproxy --without-stoken --without-libpcsclite --without-libpskc \
    --with-vpnc-script=./vpnc-script-win.js
make -j"$(nproc)" libopenconnect.la openconnect.exe
cp .libs/libopenconnect-5.dll "$dest/"
cp .libs/openconnect.exe "$dest/"
cp COPYING.LGPL "$dest/"
# Resolve the actual transitive PE imports from the package directory.
declare -A seen owners
queue=("$dest/libopenconnect-5.dll" "$dest/openconnect.exe")
for ((i=0; i<${#queue[@]}; i++)); do
    while IFS= read -r dll; do
        if [[ -z "$dll" || -v seen["${dll,,}"] ]]; then continue; fi
        seen["${dll,,}"]=1
        if [[ -f "/mingw64/bin/$dll" ]]; then
            cp "/mingw64/bin/$dll" "$dest/"
            queue+=("$dest/$dll")
            pkg=$(pacman -Qoq "/mingw64/bin/$dll")
            owners["$pkg"]=1
        fi
    done < <(objdump -p "${queue[i]}" | awk '/DLL Name:/ {print $NF}' | tr -d '\r')
done
mkdir -p "$dest/licenses" "$sources/msys2"
# The distributed MSYS2 keyring is ASCII-armored. Convert to the binary keyring
# format expected by gpgv, keeping the conversion in temporary build storage.
gpg --batch --yes --dearmor -o "$work/msys2-signers.gpg" /usr/share/pacman/keyrings/msys2.gpg
for pkg in "${!owners[@]}"; do
    read -r name version < <(pacman -Q "$pkg")
    pacman -Qi "$pkg" >> "$dest/licenses/msys2-packages.txt"
    while IFS= read -r notice; do
        if [[ -f "$notice" ]]; then
            mkdir -p "$dest/licenses/$pkg"
            cp "$notice" "$dest/licenses/$pkg/${notice##*/}"
        fi
    done < <(pacman -Qlq "$pkg" | grep '^/mingw64/share/licenses/' || true)
    cache=$work/pkg-cache
    mkdir -p "$cache"
    pacman -Sw --noconfirm --cachedir "$cache" "$pkg"
    binary=$(find "$cache" -maxdepth 1 -name "$pkg-${version#*:}-*.pkg.tar.zst" -print -quit)
    [[ -n "$binary" ]]
    base=$(bsdtar -xOf "$binary" .PKGINFO | sed -n 's/^pkgbase = //p')
    [[ -n "$base" ]]
    archive="$base-${version#*:}.src.tar.zst"
    if [[ ! -f "$sources/msys2/$archive" ]]; then
        curl --retry 3 -fsSL "https://repo.msys2.org/mingw/sources/$archive" -o "$sources/msys2/$archive"
        curl --retry 3 -fsSL "https://repo.msys2.org/mingw/sources/$archive.sig" -o "$sources/msys2/$archive.sig"
        # gpgv reads the official MSYS2 distribution keyring without modifying
        # pacman's trust database or requiring an elevated MSYS2 shell.
        gpgv --keyring "$work/msys2-signers.gpg" "$sources/msys2/$archive.sig" "$sources/msys2/$archive"
    fi
    printf '%s %s %s\n' "$pkg" "$version" "$archive" >> "$sources/msys2/source-map.txt"
done
"$dest/openconnect.exe" --version
