package com.kuon.connect;

/** CSTP split includes use either CIDR lengths or dotted IPv4 masks. */
final class Route {
    final String address;
    final int prefix;

    Route(String route) {
        String[] parts = route.split("/", -1);
        if (parts.length > 2) throw new IllegalArgumentException();
        String mask = parts.length == 1 ? "32" : parts[1];
        if (mask.contains(".")) {
            int bits = ipv4(mask);
            prefix = Integer.bitCount(bits);
            if (bits != maskBits(prefix)) throw new IllegalArgumentException();
        } else {
            prefix = Integer.parseInt(mask);
            if (prefix < 0 || prefix > 32) throw new IllegalArgumentException();
        }
        int net = ipv4(parts[0]) & maskBits(prefix);
        address = (net >>> 24) + "." + ((net >>> 16) & 255) + "." + ((net >>> 8) & 255) + "." + (net & 255);
    }

    private static int maskBits(int length) { return length == 0 ? 0 : -1 << (32 - length); }

    private static int ipv4(String text) {
        String[] bytes = text.split("\\.", -1);
        if (bytes.length != 4) throw new IllegalArgumentException();
        int result = 0;
        for (String item : bytes) {
            int n = Integer.parseInt(item);
            if (n < 0 || n > 255) throw new IllegalArgumentException();
            result = (result << 8) | n;
        }
        return result;
    }
}
