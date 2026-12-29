package com.kuon.connect;

public class RouteTest {
    public static void main(String[] args) {
        assert new Route("10.20.1.12/255.255.0.0").address.equals("10.20.0.0");
        assert new Route("10.1.0.25/24").prefix == 24;
        assert new Route("10.0.0.1").prefix == 32;
        assert new Route("0.0.0.0/0").address.equals("0.0.0.0");
        for (String invalid : new String[]{"invalid", "1.1.1.1/33", "0.0.0.0/255.0.255.0"}) {
            try {
                new Route(invalid);
                throw new AssertionError(invalid);
            } catch (IllegalArgumentException expected) { }
        }
    }
}
