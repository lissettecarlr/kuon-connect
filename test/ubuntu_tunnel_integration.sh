#!/usr/bin/env bash
# Root-only CI test. Both ends and the traffic test live in disposable namespaces.
set -euo pipefail
client_binary=$(realpath "${1:?OpenConnect binary required}")
work=$(mktemp -d)
chmod 755 "$work"
server_ns="kuon-server-$$"
client_ns="kuon-client-$$"
server_link="ks$$"
client_link="kc$$"
cleanup() {
    local status=$?
    if ((status != 0)); then
        for log in "$work/client.log" "$work/server.log"; do
            [[ ! -f "$log" ]] || cat "$log"
        done
        ip -n "$client_ns" addr show || true
        ip -n "$client_ns" route show || true
    fi
    for ns in "$client_ns" "$server_ns"; do
        if ip netns list | awk '{print $1}' | grep -Fxq "$ns"; then
            local pids
            pids=$(ip netns pids "$ns")
            if [[ -n "$pids" ]]; then
                kill -TERM $pids 2>/dev/null || true
                sleep 1
                pids=$(ip netns pids "$ns")
                if [[ -n "$pids" ]]; then kill -KILL $pids 2>/dev/null || true; fi
            fi
            ip netns del "$ns"
        fi
    done
    rm -rf "$work"
}
trap cleanup EXIT
test -c /dev/net/tun || modprobe tun
test -c /dev/net/tun
ip netns add "$server_ns"
ip netns add "$client_ns"
ip link add "$server_link" type veth peer name "$client_link"
ip link set "$server_link" netns "$server_ns"
ip link set "$client_link" netns "$client_ns"
ip -n "$server_ns" link set lo up
ip -n "$client_ns" link set lo up
ip -n "$server_ns" addr add 198.18.0.1/30 dev "$server_link"
ip -n "$client_ns" addr add 198.18.0.2/30 dev "$client_link"
ip -n "$server_ns" link set "$server_link" up
ip -n "$client_ns" link set "$client_link" up
ip -n "$server_ns" addr add 10.77.0.1/32 dev lo

openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=kuon-ci \
    -addext 'subjectAltName=IP:198.18.0.1' -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
printf 'synthetic-password\nsynthetic-password\n' | ocpasswd -c "$work/passwd" demo
cat > "$work/ocserv.conf" <<EOF
auth = "plain[passwd=$work/passwd]"
tcp-port = 4443
udp-port = 4443
listen-host = 198.18.0.1
run-as-user = nobody
run-as-group = nogroup
socket-file = $work/ocserv
server-cert = $work/cert.pem
server-key = $work/key.pem
max-clients = 2
max-same-clients = 2
device = vpns
ipv4-network = 10.55.0.0
ipv4-netmask = 255.255.255.0
route = 10.77.0.1/255.255.255.255
isolate-workers = false
EOF
ocserv --test-config -c "$work/ocserv.conf"
ip netns exec "$server_ns" ocserv -f -c "$work/ocserv.conf" -p "$work/server.pid" > "$work/server.log" 2>&1 &
server_pid=$!
for _ in $(seq 1 20); do
    if ip netns exec "$server_ns" ss -lt | grep -q ':4443'; then break; fi
    if ! kill -0 "$server_pid" 2>/dev/null; then cat "$work/server.log"; exit 1; fi
    sleep 0.5
done
# Run the distribution routing script in a separate network namespace.
printf 'synthetic-password\n' | ip netns exec "$client_ns" "$client_binary" \
    --protocol=anyconnect --non-inter --user=demo --passwd-on-stdin \
    --no-system-trust --cafile="$work/cert.pem" --no-dtls --interface=kuon-ci \
    --script=/usr/share/vpnc-scripts/vpnc-script --background --pid-file="$work/client.pid" \
    https://198.18.0.1:4443 > "$work/client.log" 2>&1 || {
        cat "$work/client.log" "$work/server.log"; exit 1;
    }
for _ in $(seq 1 20); do
    if ip -n "$client_ns" link show kuon-ci >/dev/null 2>&1; then break; fi
    sleep 0.5
done
ip -n "$client_ns" addr show kuon-ci | grep -F 'inet 10.55.0.'
ip -n "$client_ns" route get 10.77.0.1 | grep -F 'dev kuon-ci'
ip netns exec "$client_ns" ping -c 2 -W 2 10.77.0.1
kill -TERM "$(cat "$work/client.pid")"
for _ in $(seq 1 20); do
    if ! ip -n "$client_ns" link show kuon-ci >/dev/null 2>&1; then
        echo "Authenticated ocserv tunnel, split route, traffic and disconnect passed"
        exit 0
    fi
    sleep 0.5
done
cat "$work/client.log"
exit 1
