param([Parameter(Mandatory)][string]$Version)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$env:FLUTTER_ROOT = (Get-Item (Get-Command flutter).Source).Directory.Parent.FullName
$archive = "$env:RUNNER_TEMP/openconnect.exe"
$deps = "$env:RUNNER_TEMP/oc"
$url = 'https://gitlab.com/openconnect/openconnect/-/jobs/artifacts/v9.21/raw/openconnect-installer-MinGW64-GnuTLS.exe?job=MinGW64/GnuTLS'
curl.exe --fail --location --retry 3 $url -o $archive
if ((Get-FileHash $archive).Hash -ne '6ee9e8eb9bc59ef70bb0717df7f99703f8a2ccd11d8e45d58a61f9a2e6ef7d00') {
    throw 'Unexpected OpenConnect archive'
}
7z x $archive "-o$deps" '*.dll' 'vpnc-script-win.js' -y
./tool/build.ps1 -OpenConnect $deps
dart analyze lib test
flutter test --no-pub "--dart-define=APP_VERSION=$Version"
foreach ($test in 'preferences','network') {
    zig cc -target x86_64-windows-gnu -O2 "test/$($test)_win.c" -ladvapi32 -liphlpapi -lws2_32 -o "build/$test-test.exe"
    & "./build/$test-test.exe"
}
$out = "dist/KuonConnect-$Version"
foreach ($file in 'KuonConnect.exe','libopenconnect-5.dll','wintun.dll','kuon_vpn.dll','vpnc-script-win.js','data/app.so') {
    if (!(Test-Path "$out/$file")) { throw "Missing $file" }
}
Copy-Item LICENSE $out
Compress-Archive -Path $out -DestinationPath "$out-win-x64.zip"
