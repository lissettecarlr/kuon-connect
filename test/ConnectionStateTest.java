package com.kuon.connect;
public class ConnectionStateTest {
    public static void main(String[] args) {
        assert ConnectionState.endpoint(" VPN.Example.com:10443/team ").toASCIIString()
            .equals("https://vpn.example.com:10443/team");
        assert ConnectionState.endpoint("https://example.org/").toASCIIString().equals("https://example.org");
        for (String bad : new String[] {"", "http://example.org", "https://user:pw@example.org",
                "host:99999", "host?token=x", "https://example.org#anchor"}) {
            try { ConnectionState.endpoint(bad); throw new AssertionError(bad); }
            catch (IllegalArgumentException expected) { }
        }
        assert !ConnectionState.idle().active();
        for (ConnectionState.Phase phase : ConnectionState.Phase.values()) {
            ConnectionState s = new ConnectionState(phase, ConnectionState.Reason.NONE, "https://example.org",
                                                    "demo", "10.0.0.2", 0);
            assert s.active() == (phase != ConnectionState.Phase.IDLE && phase != ConnectionState.Phase.ERROR);
        }
        System.out.println("Connection screen state and endpoint checks passed");
    }
}
