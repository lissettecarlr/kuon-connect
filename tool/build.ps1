param([string]$OpenConnect="build/windows-native", [switch]$NativeOnly, [switch]$Offline, [string]$OutputDirectory)
$ErrorActionPreference='Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
$env:FLUTTER_SUPPRESS_ANALYTICS='true'
$flutterRoot = if (Test-Path '.tools/flutter/bin/flutter.bat') { (Resolve-Path '.tools/flutter').Path } else { $env:FLUTTER_ROOT }
$zig=if (Test-Path '.tools/zig/ziglang/zig.exe') { (Resolve-Path '.tools/zig/ziglang/zig.exe').Path } else {'zig.exe'}
$engine="$flutterRoot/bin/cache/artifacts/engine"
$release="$engine/windows-x64-release"
$versionMatch = (Select-String -Path pubspec.yaml -Pattern '^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$').Matches[0]
$version = $versionMatch.Groups[1].Value
$buildNumber = $versionMatch.Groups[2].Value
$out=if ($OutputDirectory) { $OutputDirectory } else { "dist/KuonConnect-$version" }
if (!(Test-Path "$OpenConnect/libopenconnect-5.dll") -or
    ![Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes((Resolve-Path "$OpenConnect/libopenconnect-5.dll"))).Contains('Kuon Connect blocked cross-origin redirect')) {
    throw 'Build the patched OpenConnect dependency with tool/windows-native.sh first.'
}
function Invoke-CheckedTool {
    param([string]$ToolName, [string[]]$Parameters)
    & $ToolName @Parameters
    if ($LASTEXITCODE -ne 0) { throw "$ToolName returned $LASTEXITCODE" }
}
New-Item -ItemType Directory -Force build,"$out/data" | Out-Null
if(!$NativeOnly){
    $pub=@('pub','get')
    if ($Offline) { $pub+='--offline' }
    Invoke-CheckedTool "$flutterRoot/bin/flutter.bat" $pub
    $define = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("APP_VERSION=$version"))
    Invoke-CheckedTool "$flutterRoot/bin/flutter.bat" @('assemble',"-dDartDefines=$define",'--output=build/bundle','-dTargetPlatform=windows-x64','-dBuildMode=release','-dTargetFile=lib/main.dart','-dTreeShakeIcons=true','release_bundle_windows-x64_assets')
    Copy-Item -Force -Recurse 'build/bundle/flutter_assets' "$out/data"
    Copy-Item -Force 'build/bundle/windows/app.so' "$out/data"
}
Copy-Item -Force "$OpenConnect/*.dll","$release/flutter_windows.dll" $out
if (Test-Path "$OpenConnect/licenses") { Copy-Item -Force -Recurse "$OpenConnect/licenses" $out }
& "$PSScriptRoot/harden-vpnc.ps1" -Source "$OpenConnect/vpnc-script-win.js" -Destination "$out/vpnc-script-win.js"
Copy-Item -Force "$engine/windows-x64/icudtl.dat" "$out/data"
Copy-Item -Force "$release/license.windows_flutter.md",'native/COPYING.LGPL' $out
$base=@('cc','-target','x86_64-windows-gnu','-O2','-s')
Invoke-CheckedTool $zig @('dlltool','-m','i386:x86-64','-d','native/openconnect.def','-l','build/oc.lib')
Invoke-CheckedTool $zig ($base+@('-shared','native/vpn.c','build/oc.lib','-lws2_32','-liphlpapi','-ladvapi32','-lshell32','-lbcrypt','-Wl,--out-implib,build/kuon_vpn.lib','-o',"$out/kuon_vpn.dll"))
$numericVersion = "$version.$buildNumber".Replace('.',',')
$resource = (Get-Content -Raw -Encoding utf8 native/app.rc).Replace('@NUMERIC_VERSION@', $numericVersion).Replace('@VERSION@', $version)
Set-Content -Encoding utf8 -Path build/kuon.rc -Value $resource
Invoke-CheckedTool $zig @('rc','/fo','build/app.res','build/kuon.rc')
Invoke-CheckedTool $zig ($base+@('-Wl,--subsystem,windows','-Wl,--out-implib,build/runner.lib','-I',$release,'native/runner.c','native/preferences.c','native/network.c','-liphlpapi','-lws2_32','-ladvapi32','build/app.res','build/kuon_vpn.lib',"$release/flutter_windows.dll.lib",'-lole32','-lshell32','-luser32','-o',"$out/KuonConnect.exe"))

