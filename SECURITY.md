# Security Policy

Kuon Connect is an early-stage VPN client. Windows packages are unsigned, and Ubuntu has passed an isolated ocserv tunnel test; Android has been tested on a physical Huawei tablet. Other environments require validation. Windows currently elevates its UI process, so the complete application directory must be protected against ordinary-user modification before granting administrative privileges.

Please report suspected vulnerabilities privately to the maintainers using GitHub's private vulnerability reporting feature when available. If private reporting is unavailable, request a private contact channel before sharing technical details.

Include the affected version and platform, reproduction steps using fictional accounts and endpoints, and the expected security behavior. Do not post passwords, session cookies, private keys, VPN configuration or confidential network details in public issues.

Use only VPN gateways you trust and are authorized to access. Check release asset checksums before installing, keep the entire installation directory protected against untrusted modifications, and update when security fixes become available.
