<div align="center">
  <img src="native/kuon.png" width="88" alt="Kuon Connect logo">
  <h1>Kuon Connect</h1>
  <p>轻量、易用的跨平台 OpenConnect VPN 客户端</p>
  <p><a href="README.en.md">English</a> · <a href="https://github.com/lissettecarlr/kuon-connect/releases">下载</a> · <a href="docs/guide.zh-CN.md">使用与构建指南</a></p>
  <a href="https://github.com/lissettecarlr/kuon-connect/actions/workflows/build.yml"><img src="https://github.com/lissettecarlr/kuon-connect/actions/workflows/build.yml/badge.svg?branch=main" alt="Build"></a>
  <img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license">
  <img src="https://img.shields.io/badge/Windows%20%7C%20Ubuntu%20%7C%20Android-blue" alt="Supported platforms">
</div>

Kuon Connect 基于 [OpenConnect](https://www.infradead.org/openconnect/) VPN 核心，为兼容 AnyConnect 协议的网关提供图形界面。可搭配 [ocserv](https://ocserv.openconnect-vpn.net/) 等服务端使用，适合个人及企业远程访问内网的场景。当前支持用户名与密码认证，Windows 和 Ubuntu 当前使用简体中文，Android 提供中英文界面。

## 界面预览

| 服务器连接 | 身份验证 |
| :---: | :---: |
| <img src="docs/screenshots/windows-connect.png" width="400" alt="服务器连接界面"> | <img src="docs/screenshots/windows-login.png" width="400" alt="身份验证界面"> |
| **连接状态** | **通用设置** |
| <img src="docs/screenshots/windows-connected.png" width="400" alt="连接状态界面"> | <img src="docs/screenshots/windows-settings.png" width="400" alt="通用设置界面"> |

以上 Windows 截图由实际界面组件渲染，使用示例域名、账号和模拟连接数据。[查看连接恢复设置](docs/screenshots/windows-recovery.png)。


### Android 响应式界面

| 平板横屏（华为真机） | 手机竖屏（平板模拟手机尺寸） |
| :---: | :---: |
| <img src="docs/screenshots/android-tablet.png" width="560" alt="Android 平板横屏"> | <img src="docs/screenshots/android-phone.png" width="205" alt="Android 手机竖屏"> |

不同设备使用自适应布局，连接流程统一为服务器、用户名、身份验证和连接详情。两张截图均由实际 Android 应用渲染，不包含真实服务器或账号。

## 功能

- 保存常用服务器地址和用户名，支持自定义 HTTPS 端口。
- Windows 和 Android 支持按需记住密码，分别通过 Windows 凭据管理器和 Android Keystore 保护。
- Windows 支持托盘驻留、登录系统后启动、自动连接、异常断线恢复和网络唤醒恢复。
- 默认拒绝无法通过证书验证的网关。
- Windows 和 Android 的连接诊断仅记录固定事件类型和时间；Android 支持中英文界面、多个常用服务器、横竖屏及手机布局。

## 下载与安装

从 [GitHub Releases](https://github.com/lissettecarlr/kuon-connect/releases) 下载对应的安装包，可使用同版本 SHA256SUMS.txt 校验文件。

| 平台 | 文件 | 安装方式 |
| --- | --- | --- |
| Windows 11 x64 | `*-win-x64.zip` | 解压完整文件夹，运行 `KuonConnect.exe` |
| Ubuntu 24.04 amd64（实验版） | `*-ubuntu-amd64.deb` | `sudo apt install ./KuonConnect-*-ubuntu-amd64.deb` |
| Android 8+ ARM64（实验版） | `*-android-arm64.apk` | 安装 APK，首次连接时授权系统 VPN |

打开客户端，输入 VPN 服务端 HTTPS 地址、用户名及密码，按系统提示授权即可连接。Windows 构建未进行代码签名。请校验文件并将完整程序目录保存在受权限保护的位置（例如由管理员写入的 Program Files 子目录），避免普通用户或其他进程篡改授权后加载的程序文件。

Ubuntu 已通过隔离网络的 ocserv 隧道与分流流量测试。Android v0.3.0 已在华为平板完成登录、建立真实 VPN 隧道、连接详情显示和横竖屏切换；手机版布局通过平板模拟手机尺寸验证。不同设备及网络环境仍需继续验证。Ubuntu 仅保存地址和用户名，Android 当前仅支持 IPv4 隧道。当前版本暂不支持 SSO、MFA、认证分组选择及设备合规检查。请在获准使用的测试网络中使用。

## 技术架构

| 组件 | 技术 |
| --- | --- |
| Windows | Flutter、Dart FFI、Win32、OpenConnect、Wintun |
| Ubuntu | Python、GTK 3、同源限制版 OpenConnect |
| Android | Java、Android VpnService、OpenConnect JNI |

仓库包含界面、连接逻辑、平台适配、测试代码和自动化构建。日常开发在 `develop`，稳定版本合入 `main`，推送对应版本的 `vX.Y.Z` 标签后自动构建并发布三端产物。

详细依赖版本、本地构建、调试、设置与重连机制请参阅 [使用与构建指南](docs/guide.zh-CN.md)。

## 安全与贡献

当前项目处于早期开发阶段。Windows 建立隧道时需要管理员权限，Ubuntu 使用系统授权辅助程序，Android 使用系统 VPN 权限。请仅连接信任且有权使用的网关。发现安全问题请按照 [安全政策](SECURITY.md) 私下报告。

欢迎提交 Issues 和 Pull Requests。请使用示例域名和虚构账户复现问题，勿上传密码、Cookie、凭据文件或真实公司网关信息。

## 许可证

项目自有代码采用 [MIT](LICENSE)。OpenConnect 及其 Java 绑定采用 [LGPL 2.1](native/COPYING.LGPL)，其他第三方组件保留各自许可证。项目与 Cisco 无关联。

第三方组件来源与许可证见 [组件清单](docs/THIRD_PARTY.md)，后续开发计划见 [路线图](docs/ROADMAP.md)。
