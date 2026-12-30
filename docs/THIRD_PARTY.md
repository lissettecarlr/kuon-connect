# Third-party components

Kuon Connect's original application code is MIT-licensed. Packaging uses components with their own license terms. Release archives include their license notices, and the corresponding source archives are published alongside the binaries.

| Component | Platform | Source and distribution |
| --- | --- | --- |
| OpenConnect 9.21 | All | [Upstream source](https://www.infradead.org/openconnect/download/openconnect-9.21.tar.gz), LGPL 2.1. The included [same-origin patch](../patches/openconnect-9.21-same-origin.patch) limits redirects across HTTPS host and port. Source archives contain the original tarball and patch. |
| Windows routing script | Windows | [vpnc-scripts revision](https://gitlab.com/openconnect/vpnc-scripts/-/tree/6cdb2fe2d75be324564fe27ff85a5e1bb17a66b0), GPL 2.0. The original script and generated hardened script are included in the Windows source archive with GPL text and the build-time guard. |
| Wintun 0.14.1 | Windows | Official [prebuilt distribution](https://www.wintun.net/builds/wintun-0.14.1.zip), used through the permitted API. The prebuilt binary license is included. Wintun source is available separately from its publisher. |
| MinGW runtime and native dependencies | Windows | Installed from MSYS2 MINGW64. Packaging records the exact DLL owners, installed versions and package licenses, and retrieves the matching MSYS2 signed source packages. |
| Flutter engine and Dart packages | Windows | Flutter engine notices are included with the ZIP, Dart packages and versions are recorded in pubspec.lock. |
| GnuTLS and dependencies | Android | GNU TLS, GMP, Nettle, libtasn1 and libxml2 are built from the exact verified source downloads in android/native.sh. Source bundles include these archives and the OpenConnect patch. License texts are included in the APK and source archives. |
| Distribution libraries and vpnc-scripts | Ubuntu | System packages installed from the Ubuntu repositories. The package includes the patched OpenConnect CLI and uses system vpnc-scripts. The OpenConnect source is provided alongside the binary. |

Build instructions and exact source download digests are available in [the build scripts](../tool/openconnect-source.sh), [Windows build](../tool/windows-native.sh), [Ubuntu build](../ubuntu/native.sh) and [Android build](../android/native.sh). These scripts explain how to rebuild the modified OpenConnect and linked components, using their corresponding source archives.

The release checksums cover both client packages and source archives. License notices and source availability should be reviewed again when dependencies change.
