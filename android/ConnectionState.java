package com.kuon.connect;

import java.net.URI;

/** Shared state vocabulary for Android's screens and the VPN service. */
final class ConnectionState {
    enum Phase { IDLE, CONTACT, PASSWORD, AUTH, TUNNEL, ONLINE, STOPPING, ERROR }
    enum Reason { NONE, NETWORK, CERTIFICATE, UNSUPPORTED, AUTH, ROUTES, PERMISSION, TIMEOUT, INTERRUPTED, STORAGE }
    final Phase phase;
    final Reason reason;
    final String server, user, address;
    final long connectedAt;

    ConnectionState(Phase phase, Reason reason, String server, String user, String address, long connectedAt) {
        this.phase = phase;
        this.reason = reason;
        this.server = server;
        this.user = user;
        this.address = address;
        this.connectedAt = connectedAt;
    }

    static ConnectionState idle() {
        return new ConnectionState(Phase.IDLE, Reason.NONE, "", "", "", 0);
    }

    boolean active() {
        return phase != Phase.IDLE && phase != Phase.ERROR;
    }

    static URI endpoint(String text) {
        String value = text.trim();
        if (!value.contains("://")) value = "https://" + value;
        URI url = URI.create(value);
        if (!"https".equalsIgnoreCase(url.getScheme()) || url.getHost() == null ||
            url.getUserInfo() != null || url.getQuery() != null || url.getFragment() != null ||
            url.getPort() == 0 || url.getPort() > 65535 || value.length() > 900)
            throw new IllegalArgumentException();
        return URI.create("https://" + url.getRawAuthority().toLowerCase(java.util.Locale.ROOT) +
                          (url.getRawPath() == null || "/".equals(url.getRawPath()) ? "" : url.getRawPath()));
    }
}
