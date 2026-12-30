#!/usr/bin/env bash
set -euo pipefail
root=$PWD
dest=$PWD/build/android-native
mkdir -p "$dest/sources"
work=$(mktemp -d)
bash tool/openconnect-source.sh "$work"
cd "$work"
get() {
    local archive=${1##*/}
    curl --retry 3 -fsSL "$1" -o "$archive"
    echo "$2  $archive" | sha256sum -c -
    tar -xf "$archive"
}
get https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898
get https://mirrors.kernel.org/gnu/nettle/nettle-3.10.2.tar.gz fe9ff51cb1f2abb5e65a6b8c10a92da0ab5ab6eaf26e7fc2b675c45f1fb519b5
get https://mirrors.kernel.org/gnu/libtasn1/libtasn1-4.21.0.tar.gz 1d8a444a223cc5464240777346e125de51d8e6abf0b8bac742ac84609167dc87
get https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-3.8.14.tar.xz 7e2d258071f5db9620aa7ff34259331d004f7beafa3eb18560cfaf60acfbf02a
get https://download.gnome.org/sources/libxml2/2.14/libxml2-2.14.5.tar.xz 03d006f3537616833c16c53addcdc32a0eb20e55443cba4038307e3fa7d8d44b

export ANDROID_NDK_ROOT="${ANDROID_NDK_HOME:?}"
tc=$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64
export PATH="$tc/bin:$PATH"
prefix=$work/deps
jobs=$(nproc)
export CC=aarch64-linux-android26-clang CXX=aarch64-linux-android26-clang++ AR=llvm-ar RANLIB=llvm-ranlib STRIP=llvm-strip
export CFLAGS="-O2 -fPIC" LDFLAGS="-Wl,-z,max-page-size=16384"
export PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig"
export CPPFLAGS="-I$prefix/include"
export LDFLAGS="$LDFLAGS -L$prefix/lib"
common=(--host=aarch64-linux-android --prefix="$prefix" --disable-shared --enable-static)
(
    cd gmp-6.3.0
    ./configure "${common[@]}" --with-pic --disable-assembly
    make -s -j"$jobs" install
)
(
    cd nettle-3.10.2
    ./configure "${common[@]}"
    make -s -j"$jobs" install
)
(
    cd libtasn1-4.21.0
    ./configure "${common[@]}" --disable-doc
    make -s -j"$jobs" install
)
(
    cd gnutls-3.8.14
    ./configure "${common[@]}" --with-included-unistring \
      --without-p11-kit --disable-doc --disable-tools --disable-tests --disable-nls \
      --disable-cxx --disable-openssl-compatibility \
      --disable-srp-authentication --disable-anon-authentication \
      ac_cv_func_malloc_0_nonnull=yes ac_cv_func_realloc_0_nonnull=yes
    make -s -j"$jobs" install
)
(
    cd libxml2-2.14.5
    ./configure "${common[@]}" --without-python --without-iconv --without-zlib --without-lzma --without-http
    make -s -j"$jobs" install
)

cd openconnect-9.21
GNUTLS_LIBS="$(pkg-config --static --libs gnutls)" LIBXML2_LIBS="$(pkg-config --static --libs libxml-2.0)" \
./configure --host=aarch64-linux-android --prefix="$prefix" --with-java="$tc/sysroot/usr/include" \
    --enable-jni-standalone --disable-symvers --disable-static --enable-shared --disable-nls --disable-docs \
    --with-gnutls --without-openssl --without-gssapi --without-libproxy --without-lz4 \
    --without-stoken --without-libpcsclite --without-libpskc \
    --with-vpnc-script=/etc/vpnc/vpnc-script LIBS="-llog -ldl" ZLIB_LIBS=-lz ZLIB_CFLAGS="-I$tc/sysroot/usr/include"
make -s -j"$jobs" libopenconnect.la
llvm-strip --strip-unneeded .libs/libopenconnect.so -o "$dest/libopenconnect.so"
llvm-nm -D "$dest/libopenconnect.so" > symbols.txt
grep -w Java_org_infradead_libopenconnect_LibOpenConnect_init symbols.txt
llvm-readelf -d "$dest/libopenconnect.so" | grep NEEDED
grep -aFq 'Kuon Connect blocked cross-origin redirect' "$dest/libopenconnect.so"
cp java/src/org/infradead/libopenconnect/LibOpenConnect.java "$dest/"
cp COPYING.LGPL "$dest/OpenConnect.txt"
cd "$work"
for component in gmp-6.3.0 nettle-3.10.2 libtasn1-4.21.0 gnutls-3.8.14 libxml2-2.14.5; do
    while IFS= read -r notice; do
        cp "$notice" "$dest/$component-${notice##*/}.txt"
    done < <(find "$component" -maxdepth 1 -type f \( -iname 'copying*' -o -iname 'license*' -o -iname 'copyright*' \))
done
cp "$work"/*.tar.* "$work"/*.patch "$dest/sources/"
