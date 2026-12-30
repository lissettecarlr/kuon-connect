# Kuon Connect 使用与开发指南

[返回项目主页](../README.md)

Kuon Connect 是一款基于 [OpenConnect](https://gitlab.com/openconnect/openconnect) 的 VPN 客户端，支持通过用户名和密码连接兼容 AnyConnect 协议的网关。各平台均可记住服务器地址和用户名，暂不支持分组选择、SSO、额外验证码或设备检查。

## 下载与安装

在 [Releases](https://github.com/lissettecarlr/kuon-connect/releases) 下载适合设备的文件。可用同版本的 `SHA256SUMS.txt` 核对下载内容。Windows 版可使用 PowerShell 的 `Get-FileHash`，Ubuntu 可使用 `sha256sum`。

| 平台 | 安装包 | 实现与支持范围 |
| --- | --- | --- |
| Windows 11 x64 | `*-win-x64.zip` | Flutter、OpenConnect 9.21、Wintun。支持系统凭据、托盘、开机启动和断线恢复。EXE 未签名。 |
| Ubuntu 24.04 amd64 | `*-ubuntu-amd64.deb` | GTK 3 与随包提供的同源限制版 OpenConnect 9.21。需要图形桌面、系统授权代理和 TUN 设备。 |
| Android 8.0 及以上 ARM64 | `*-android-arm64.apk` | Android VpnService 与 OpenConnect 9.21 JNI。支持 IPv4 隧道和 IPv4 包含路由。遇到排除路由或 IPv6 包含路由时结束连接。 |

Ubuntu 和 Android 仍需继续设备回归。Ubuntu 密码仅用于本次连接，已经通过隔离 ocserv 隧道和流量测试。Android 0.3.0 已在华为平板建立真实 VPN 隧道并验证分步骤连接、连接状态页、横竖屏切换和设置页。手机版适配使用平板模拟手机尺寸验证，仍需更多实体手机测试。请先在获准使用的测试环境验证。

### Ubuntu

在下载目录运行 `sudo apt install ./KuonConnect-*-ubuntu-amd64.deb`，在应用菜单打开 Kuon Connect。输入地址、用户名和密码，连接时确认系统授权。图形界面使用当前用户身份运行，授权后的辅助程序负责建立和关闭隧道。关闭窗口会结束连接。

### Android

安装 Releases 中的 APK，首次连接时允许系统建立 VPN。打开客户端可以断开连接。开发分支生成独立包名的 Preview 测试 APK，可与正式版共存。develop 推送生成的 Preview 使用独立固定签名，可连续覆盖升级。未配置预览密钥的本地构建和拉取请求使用临时测试签名。正式版本使用独立固定签名，可覆盖升级。

### Windows

1. 完整解压 Windows x64 压缩包，保留同目录的 DLL 和 `data` 文件夹，运行 `KuonConnect.exe`。
2. 输入 HTTPS 服务器地址，点击「连接」，确认用户名后点击「下一步」。如果原有连接仍在线，请先在原客户端断开。
3. 按提示完成 Windows 管理员授权。客户端会重新启动，请再次确认用户名，输入密码并选择是否记住密码。也可以直接以管理员身份运行。
4. 连接后，默认关闭窗口会保留托盘图标。右键点击图标可断开连接或退出。

地址和用户名在网关请求密码时记录到当前用户的 %LOCALAPPDATA%/Kuon Connect/profiles.json。密码默认不保存，勾选后只在认证通过时写入 Windows 凭据管理器。手动连接时点击「连接」使用已有凭据，取消勾选会删除当前条目。切换账户前可用「忘记密码」移除旧凭据。网关返回密码表单不代表账号有效。

## Windows 设置

点击主窗口右上角的齿轮打开设置页，左侧可切换「通用」「连接」「日志」和「关于」。返回主窗口会保留连接状态和已填写的内容。「关于」显示软件名称和构建时从 pubspec.yaml 读取的版本号。

「通用」中的开关分别生效，设置按 Windows 用户保存。开机启动和启动后自动连接默认关闭。

- 「开机自动启动」在当前用户登录 Windows 后启动本程序。移动程序目录后请在新目录中重新开启。移除程序前请先关闭此选项。
- 「启动后自动连接」在打开程序时尝试连接最近使用的服务器和账号。已有连接冲突时暂停，未保存密码时需要手动输入。已记住密码时仍可能需要确认 Windows 管理员授权。认证失败不会反复提交密码。

- 「关闭窗口时最小化到托盘」默认开启。在托盘菜单中选择「退出」才会关闭程序并断开隧道。关闭此选项后，点窗口关闭按钮直接退出。
- 「启动时最小化到托盘」默认关闭。后台启动时，需要输入密码或出现错误会显示窗口。托盘图标随状态改变颜色，右键可取消重试或断开连接。

要在重启后尝试自动连接，请先成功登录并记住密码，再打开前两个开关。更换客户端时请先关闭旧客户端的开机启动，避免两个程序同时连接同一个网关。

## Windows 连接恢复

「连接」页默认开启异常断开后自动重连、网络恢复后自动连接、睡眠唤醒后恢复连接。第一项控制客户端的后续重试和恢复策略。关闭这项后，OpenConnect 在传输中断时仍可能立即尝试一次原会话修复。手动断开、取消或退出不会触发自动登录。

- 客户端按秒检查 Windows 网卡和网关变化，并接收睡眠唤醒通知。检测到断网时等待网络恢复，不消耗重试次数。切换网络、恢复或唤醒时，尚存的隧道优先尝试恢复原会话。关闭网络恢复选项后，明确检测到断网会结束连接。
- 隧道启用 OpenConnect 对端存活检测。网卡状态只说明本地网络状况，不能证明某项内网业务可用。网卡仍然在线的断网情况需要等待协议检测或系统超时。
- 网关不可用时按 5、10、20、40、60 秒逐步重试，默认最多等待 60 秒，可设置 15、30、60 或 120 秒。次数可选 3、5、10 或无限，默认无限。计时从上一次连接尝试返回后开始，可提前点击「立即重试」。
- 服务端明确断开、证书异常、认证失败或密码提交结果不确定时停止重试。会话过期时尝试重新认证，只有已保存密码才会自动提交。遇到连续过期或短时间内多次中断会暂停，防止反复抢占同一账号。服务器如果只关闭底层网络连接，无法保证准确识别多设备挤下线。
- 「日志」页最多保存最近 200 条事件。文件位于 %LOCALAPPDATA%/Kuon Connect/events.json。只记录固定事件代码和时间，不写入账号、地址、密码、Cookie 或服务器返回原文。点击「清空」移除历史事件。

## 持续集成与发版

- 在 `develop` 开发，验证通过后合并到 `main`。分支推送和拉取请求只运行构建和测试，产物保存在 [Actions](https://github.com/lissettecarlr/kuon-connect/actions)。
- 版本来源为 `pubspec.yaml` 中的 `version`。每次升级都要递增加号后的 Android versionCode，例如从 `0.2.0+2` 更新为 `0.2.1+3`。
- 在 `main` 的发布提交上创建并推送与版本一致的 `v主版本.次版本.修订号` 标签。工作流检查标签指向的提交是否已合入 `main`。三端构建和校验全部成功后，自动创建 GitHub Release，附上 ZIP、DEB、APK、对应第三方源码包和 SHA-256 校验文件。
- Android 正式签名使用 Actions Secrets 中的 `ANDROID_KEYSTORE_BASE64` 和 `ANDROID_KEYSTORE_PASSWORD`。PKCS#12 别名为 `kuon`。签名步骤校验固定证书指纹。不要提交签名文件或密码。

### 在 Linux 上构建 Ubuntu 和 Android 版本

安装 libgnutls28-dev、libxml2-dev、zlib1g-dev、liblz4-dev、pkg-config 和 GNU 构建工具。在项目根目录依次运行 `bash ubuntu/native.sh` 和 `bash ubuntu/package.sh 0.3.0` 可生成 DEB。安装后可用 `xvfb-run -a /usr/bin/python3 ubuntu/smoke.py` 验证桌面窗口。

Android 构建使用 JDK 17、Android SDK 35、Build Tools 35.0.0、Android NDK 及常用 GNU 构建工具。设置 `ANDROID_HOME`、`ANDROID_NDK_HOME` 后依次运行 `bash android/native.sh` 和 `bash android/package.sh 0.3.0`。本地测试签名可运行 `GITHUB_REF_TYPE=branch GITHUB_REF=refs/heads/develop bash android/sign.sh 0.3.0`。依赖来源、版本和摘要见 [native.sh](../android/native.sh)。

### 在 Windows 上构建和验证

使用 Flutter 3.50.4、Dart 3.14.4、Zig 0.14.1，以及通过 MSYS2 MINGW64 构建的 OpenConnect 9.21 x64。同源限制补丁在三个平台统一应用。构建脚本使用 Flutter assemble 生成 Windows AOT 和资源，通过 Zig 的 C 工具链链接自定义 Win32 窗口，使用 Flutter 官方 Windows 引擎。无需安装 Visual Studio。原生接口声明见 [native/openconnect.h](../native/openconnect.h)，上游为 https://gitlab.com/openconnect/openconnect/-/tree/v9.21 。

先按 [构建工作流](../.github/workflows/build.yml) 安装 MSYS2 依赖，在 MINGW64 shell 运行 `bash tool/windows-native.sh`，再使用 `tool/windows-ci.ps1 -Version 0.3.0` 下载并校验路由脚本和 Wintun、构建及测试完整 Windows 包。在项目根目录使用 PowerShell 7。默认查找 .tools/flutter 和 .tools/zig/ziglang/zig.exe，也可设置 FLUTTER_ROOT 并把 zig.exe 加入 PATH。构建前退出旧版应用。可用 -OpenConnect 指定包含 DLL 与 vpnc-script-win.js 的目录。已缓存依赖时支持 -Offline。

    ./tool/build.ps1
    ./.tools/flutter/bin/dart.bat analyze lib test
    ./.tools/flutter/bin/flutter.bat test --no-pub --dart-define=APP_VERSION=0.3.0
    ./.tools/zig/ziglang/zig.exe cc -target x86_64-windows-gnu -O2 test/preferences_win.c -ladvapi32 -o build/prefs-test.exe
    ./build/prefs-test.exe
    ./.tools/zig/ziglang/zig.exe cc -target x86_64-windows-gnu -O2 test/network_win.c -liphlpapi -lws2_32 -o build/network-test.exe
    ./build/network-test.exe

可选的 --check-gateway 参数使用本地最近一条地址和用户名发起一次真实认证，收到密码请求即取消，不会读取或提交密码。退出码 0 表示收到了密码表单并已取消，20 表示缺少配置或启动失败，21 表示取消异常，22 表示本地异常，其他非零值表示网络或认证流程未到密码步骤。仅对获准测试的网关使用。

Windows 版本没有常驻服务，授权后的界面进程以管理员权限运行，请将完整目录放在普通用户无法修改的受保护目录（例如由管理员复制到 Program Files 子目录）中再运行。

## 许可

本项目自有代码使用 [MIT 许可证](../LICENSE)。OpenConnect 及其 Java 绑定遵循 [LGPL 2.1](../native/COPYING.LGPL)，其他第三方组件保留各自的许可。组件来源、许可及源码包说明见 [第三方组件清单](THIRD_PARTY.md)。
