#!/usr/bin/env bash
set -euo pipefail
root=$PWD
dest=$PWD/build/android-native
mkdir -p "$dest"
work=$(mktemp -d)
cd "$work"
get() {
    local archive=${1##*/}
    curl --retry 3 -fsSL "$1" -o "$archive"
    echo "$2  $archive" | sha256sum -c -
    tar -xf "$archive"
}
get https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz 809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
get https://download.gnome.org/sources/libxml2/2.13/libxml2-2.13.9.tar.xz a2c9ae7b770da34860050c309f903221c67830c86e4a7e760692b803df95143a
get https://www.infradead.org/openconnect/download/openconnect-9.21.tar.gz 5b32369467db6e5f317aa1ed12cfcbb81ed00bdbc765450b6bfcbdc300944a58

export ANDROID_NDK_ROOT="${ANDROID_NDK_HOME:?}"
tc=$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64
export PATH="$tc/bin:$PATH"
prefix=$work/deps
jobs=$(nproc)
(
    cd openssl-3.5.10
    ./Configure android-arm64 -D__ANDROID_API__=26 --prefix="$prefix" --libdir=lib no-shared no-tests no-module no-apps
    make -s -j"$jobs" build_libs
    make -s install_dev
)
export CC=aarch64-linux-android26-clang AR=llvm-ar RANLIB=llvm-ranlib STRIP=llvm-strip
export CFLAGS="-O2 -fPIC" LDFLAGS="-Wl,-z,max-page-size=16384"
export PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig"
(
    cd libxml2-2.13.9
    ./configure --host=aarch64-linux-android --prefix="$prefix" --disable-shared --without-python \
      --without-iconv --without-zlib --without-lzma --without-http --without-ftp
    make -s -j"$jobs" install
)
cd openconnect-9.21
./configure --host=aarch64-linux-android --prefix="$prefix" --with-java="$tc/sysroot/usr/include" \
    --enable-jni-standalone --disable-symvers --disable-static --enable-shared --disable-nls --disable-docs \
    --without-gnutls --with-openssl --without-gssapi --without-libproxy --without-lz4 \
    --with-vpnc-script=/etc/vpnc/vpnc-script LIBS="-llog -ldl" ZLIB_LIBS=-lz ZLIB_CFLAGS="-I$tc/sysroot/usr/include"
make -s -j"$jobs" libopenconnect.la
llvm-strip --strip-unneeded .libs/libopenconnect.so -o "$dest/libopenconnect.so"
llvm-nm -D "$dest/libopenconnect.so" > symbols.txt
grep -w Java_org_infradead_libopenconnect_LibOpenConnect_init symbols.txt
llvm-readelf -d "$dest/libopenconnect.so" | grep NEEDED
cp java/src/org/infradead/libopenconnect/LibOpenConnect.java "$dest/"
cp ../openssl-3.5.10/LICENSE.txt "$dest/OpenSSL.txt"
cp ../libxml2-2.13.9/Copyright "$dest/libxml2.txt"
cp "$root/native/COPYING.LGPL" "$dest/OpenConnect.txt"
