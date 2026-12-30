<div align="center">
  <img src="native/kuon.png" width="88" alt="Kuon Connect logo">
  <h1>Kuon Connect</h1>
  <p>A lightweight graphical VPN client powered by OpenConnect.</p>
  <p><a href="README.md">简体中文</a> · <a href="https://github.com/lissettecarlr/kuon-connect/releases">Downloads</a></p>
</div>

Kuon Connect connects to AnyConnect-compatible gateways, including ocserv, using username and password authentication. Windows and Ubuntu currently use Simplified Chinese; Android offers English and Simplified Chinese.

## Screenshots

| Connect | Authentication |
| :---: | :---: |
| <img src="docs/screenshots/windows-connect.png" width="400" alt="Connect screen"> | <img src="docs/screenshots/windows-login.png" width="400" alt="Authentication screen"> |
| **Connected** | **Settings** |
| <img src="docs/screenshots/windows-connected.png" width="400" alt="Connection status"> | <img src="docs/screenshots/windows-settings.png" width="400" alt="General settings"> |

The screenshots are rendered from the actual Windows UI with example credentials and simulated connection state.

## Features

- Save server addresses and usernames.
- Optional password storage through Windows Credential Manager or Android Keystore. Windows can also run from the system tray.
- Windows supports automatic startup, optional automatic connection, and reconnection after network interruption or wake.
- Reject gateways that fail normal certificate validation.

## Installation

Download the appropriate package from [Releases](https://github.com/lissettecarlr/kuon-connect/releases) and verify it using the matching SHA256SUMS.txt.

| Platform | Package | How to install |
| --- | --- | --- |
| Windows 11 x64 | Windows ZIP | Extract the entire directory and run KuonConnect.exe. |
| Ubuntu 24.04 amd64 (experimental) | DEB | Run `sudo apt install ./KuonConnect-*-ubuntu-amd64.deb`. |
| Android 8+ ARM64 (experimental) | APK | Install the APK and grant system VPN permission when connecting. |

Ubuntu has passed isolated ocserv tunnel and traffic tests. Android v0.2.1 established a real VPN tunnel on a Huawei tablet. The v0.3.0 development version aligns Android with the Windows connection flow and requires further device testing. Ubuntu remembers server addresses and usernames only. Android supports IPv4 tunnels. Group selection, SSO, MFA and device compliance checks are currently unsupported.

Windows binaries are unsigned. Use a trusted installation directory and connect only to trusted, authorized gateways.

## Development

Windows uses Flutter, Dart FFI and Win32 with OpenConnect and Wintun. Ubuntu uses GTK 3 and the packaged origin-restricted OpenConnect client. Android uses Java, VpnService and OpenConnect JNI. The repository includes build scripts, tests and releases triggered by version tags on main. See the [Chinese build and usage guide](docs/guide.zh-CN.md) for details.

Please report vulnerabilities privately following the [security policy](SECURITY.md). Use fictional server addresses and accounts when reporting issues.

## License

Kuon Connect's own code is licensed under [MIT](LICENSE). OpenConnect and its Java bindings are licensed under [LGPL 2.1](native/COPYING.LGPL). Third-party components retain their respective licenses. Kuon Connect is not affiliated with Cisco.

See the [third-party components](docs/THIRD_PARTY.md) and [roadmap](docs/ROADMAP.md) for details.
