param([Parameter(Mandatory)][string]$Version)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$env:FLUTTER_ROOT = (Get-Item (Get-Command flutter).Source).Directory.Parent.FullName
$archive = "$env:RUNNER_TEMP/openconnect.exe"
$deps = "build/windows-native"
$url = 'https://gitlab.com/openconnect/openconnect/-/jobs/artifacts/v9.21/raw/openconnect-installer-MinGW64-GnuTLS.exe?job=MinGW64/GnuTLS'
curl.exe --fail --location --retry 3 $url -o $archive
if ((Get-FileHash $archive).Hash -ne '6ee9e8eb9bc59ef70bb0717df7f99703f8a2ccd11d8e45d58a61f9a2e6ef7d00') {
    throw 'Unexpected OpenConnect archive'
}
7z x $archive "-o$deps" 'vpnc-script-win.js' -y
$wintun="$env:RUNNER_TEMP/wintun-0.14.1.zip"
curl.exe --fail --location --retry 3 'https://www.wintun.net/builds/wintun-0.14.1.zip' -o $wintun
if ((Get-FileHash $wintun).Hash -ne '07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51') { throw 'Unexpected Wintun archive' }
$driver="$env:RUNNER_TEMP/wintun"
Expand-Archive $wintun $driver
Copy-Item "$driver/wintun/bin/amd64/wintun.dll" $deps
Copy-Item "$driver/wintun/LICENSE.txt" "$deps/licenses/Wintun.txt"
Copy-Item native/vpnc-script-COPYING.GPL "$deps/licenses/vpnc-script-GPL-2.0.txt"
Copy-Item "$deps/vpnc-script-win.js" build/windows-sources/vpnc-script-win.original.js
./tool/build.ps1 -OpenConnect $deps
node test/vpnc_guard_test.js "dist/KuonConnect-$Version/vpnc-script-win.js"
dart analyze lib test
flutter test --no-pub "--dart-define=APP_VERSION=$Version"
foreach ($test in 'preferences','network') {
    zig cc -target x86_64-windows-gnu -O2 "test/$($test)_win.c" -ladvapi32 -liphlpapi -lws2_32 -o "build/$test-test.exe"
    & "./build/$test-test.exe"
}
zig cc -target x86_64-windows-gnu -O2 test/credential_target_win.c -lbcrypt -o build/credential-target-test.exe
& ./build/credential-target-test.exe
$out = "dist/KuonConnect-$Version"
foreach ($file in 'KuonConnect.exe','libopenconnect-5.dll','wintun.dll','kuon_vpn.dll','vpnc-script-win.js','data/app.so') {
    if (!(Test-Path "$out/$file")) { throw "Missing $file" }
}
Copy-Item LICENSE $out
Copy-Item "$out/vpnc-script-win.js" build/windows-sources/vpnc-script-win.js
Copy-Item native/vpnc-guard.js,tool/harden-vpnc.ps1,tool/windows-native.sh,tool/openconnect-source.sh build/windows-sources
Copy-Item "$driver/wintun/LICENSE.txt" build/windows-sources/Wintun-prebuilt-license.txt
Copy-Item native/vpnc-script-COPYING.GPL build/windows-sources
Compress-Archive -Path $out -DestinationPath "$out-win-x64.zip"
tar -czf "$out-windows-sources.tar.gz" -C build/windows-sources .
