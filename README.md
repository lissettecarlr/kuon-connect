# Kuon Connect

Kuon Connect 是一款基于 Flutter 和 [OpenConnect](https://gitlab.com/openconnect/openconnect) 的桌面 VPN 客户端，支持保存常用服务器和用户名、按需记住密码、托盘运行和断线重连。

当前版本 **0.2.0** 在 Windows 11 x64 上测试，使用 Dart FFI、OpenConnect 9.21 和 Wintun。目前仅适配 Windows，支持通过用户名和密码连接兼容 AnyConnect 协议的网关。暂不支持分组选择、SSO、额外验证码或设备检查。

## 使用

1. 完整解压 Windows x64 压缩包，保留同目录的 DLL 和 `data` 文件夹，运行 `KuonConnect.exe`。
2. 输入 HTTPS 服务器地址，点击「连接」，确认用户名后点击「下一步」。如果原有连接仍在线，请先在原客户端断开。
3. 按提示完成 Windows 管理员授权。客户端会重新启动，请再次确认用户名，输入密码并选择是否记住密码。也可以直接以管理员身份运行。
4. 连接后，默认关闭窗口会保留托盘图标。右键点击图标可断开连接或退出。

地址和用户名在网关请求密码时记录到当前用户的 %LOCALAPPDATA%/Kuon Connect/profiles.json。密码默认不保存，勾选后只在认证通过时写入 Windows 凭据管理器。手动连接时点击「连接」使用已有凭据，取消勾选会删除当前条目。切换账户前可用「忘记密码」移除旧凭据。网关返回密码表单不代表账号有效。

## 设置

点击主窗口右上角的齿轮打开设置页，左侧可切换「通用」「连接」「日志」和「关于」。返回主窗口会保留连接状态和已填写的内容。「关于」显示软件名称和构建时从 pubspec.yaml 读取的版本号。

「通用」中的开关分别生效，设置按 Windows 用户保存。开机启动和启动后自动连接默认关闭。

- 「开机自动启动」在当前用户登录 Windows 后启动本程序。移动程序目录后请在新目录中重新开启。移除程序前请先关闭此选项。
- 「启动后自动连接」在打开程序时尝试连接最近使用的服务器和账号。已有连接冲突时暂停，未保存密码时需要手动输入。已记住密码时仍可能需要确认 Windows 管理员授权。认证失败不会反复提交密码。

- 「关闭窗口时最小化到托盘」默认开启。在托盘菜单中选择「退出」才会关闭程序并断开隧道。关闭此选项后，点窗口关闭按钮直接退出。
- 「启动时最小化到托盘」默认关闭。后台启动时，需要输入密码或出现错误会显示窗口。托盘图标随状态改变颜色，右键可取消重试或断开连接。

要在重启后尝试自动连接，请先成功登录并记住密码，再打开前两个开关。更换客户端时请先关闭旧客户端的开机启动，避免两个程序同时连接同一个网关。

## 连接恢复

「连接」页默认开启异常断开后自动重连、网络恢复后自动连接、睡眠唤醒后恢复连接。第一项控制客户端的后续重试和恢复策略。关闭这项后，OpenConnect 在传输中断时仍可能立即尝试一次原会话修复。手动断开、取消或退出不会触发自动登录。

- 客户端按秒检查 Windows 网卡和网关变化，并接收睡眠唤醒通知。检测到断网时等待网络恢复，不消耗重试次数。切换网络、恢复或唤醒时，尚存的隧道优先尝试恢复原会话。关闭网络恢复选项后，明确检测到断网会结束连接。
- 隧道启用 OpenConnect 对端存活检测。网卡状态只说明本地网络状况，不能证明某项内网业务可用。网卡仍然在线的断网情况需要等待协议检测或系统超时。
- 网关不可用时按 5、10、20、40、60 秒逐步重试，默认最多等待 60 秒，可设置 15、30、60 或 120 秒。次数可选 3、5、10 或无限，默认无限。计时从上一次连接尝试返回后开始，可提前点击「立即重试」。
- 服务端明确断开、证书异常、认证失败或密码提交结果不确定时停止重试。会话过期时尝试重新认证，只有已保存密码才会自动提交。遇到连续过期或短时间内多次中断会暂停，防止反复抢占同一账号。服务器如果只关闭底层网络连接，无法保证准确识别多设备挤下线。
- 「日志」页最多保存最近 200 条事件。文件位于 %LOCALAPPDATA%/Kuon Connect/events.json。只记录固定事件代码和时间，不写入账号、地址、密码、Cookie 或服务器返回原文。点击「清空」移除历史事件。

## 构建和验证

本机使用 Flutter 3.50.4、Dart 3.14.4、Zig 0.14.1 和 Scoop 的 OpenConnect 9.21 x64。构建脚本使用 Flutter assemble 生成 Windows AOT 和资源，通过 Zig 的 C 工具链链接自定义 Win32 窗口，使用 Flutter 官方 Windows 引擎。无需安装 Visual Studio。原生接口声明见 native/openconnect.h，上游为 https://gitlab.com/openconnect/openconnect/-/tree/v9.21 。

在项目根目录使用 PowerShell 7。默认查找 .tools/flutter 和 .tools/zig/ziglang/zig.exe，也可设置 FLUTTER_ROOT 并把 zig.exe 加入 PATH。构建前退出旧版应用。可用 -OpenConnect 指定包含 DLL 与 vpnc-script-win.js 的目录。已缓存依赖时支持 -Offline。

    ./tool/build.ps1
    ./.tools/flutter/bin/dart.bat analyze lib test
    ./.tools/flutter/bin/flutter.bat test --no-pub --dart-define=APP_VERSION=0.2.0
    ./.tools/zig/ziglang/zig.exe cc -target x86_64-windows-gnu -O2 test/preferences_win.c -ladvapi32 -o build/prefs-test.exe
    ./build/prefs-test.exe
    ./.tools/zig/ziglang/zig.exe cc -target x86_64-windows-gnu -O2 test/network_win.c -liphlpapi -lws2_32 -o build/network-test.exe
    ./build/network-test.exe

可选的 --check-gateway 参数使用本地最近一条地址和用户名发起一次真实认证，收到密码请求即取消，不会读取或提交密码。退出码 0 表示收到了密码表单并已取消，20 表示缺少配置或启动失败，21 表示取消异常，22 表示本地异常，其他非零值表示网络或认证流程未到密码步骤。仅对获准测试的网关使用。

此构建未签名，面向本机测试。分发前需核验所有依赖的许可证与源码提供义务、签名、运行库和驱动，实测路由、DNS、异常断线重连与退出恢复。本版没有常驻服务，授权后的界面进程以管理员权限运行，请仅从受信任的完整目录启动。
