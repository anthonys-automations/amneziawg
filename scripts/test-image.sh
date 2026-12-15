#!/usr/bin/env bash
# End-to-end test of the runtime image: two containers on a private Docker
# network bring up an obfuscated tunnel with awg-quick (which falls back to the
# amneziawg-go userspace daemon and configures it through awg) and ping each
# other across it. Needs NET_ADMIN and /dev/net/tun, as the image does in use.
set -euo pipefail

image=${1:?usage: test-image.sh IMAGE}
run_id="awg-test-$$"
network="${run_id}-net"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}
pass() {
    echo "ok: $*"
}

cleanup() {
    docker rm -f "${run_id}-a" "${run_id}-b" >/dev/null 2>&1 || true
    docker network rm "${network}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

expected=$(docker run --rm "${image}")
[[ ${expected} == "amneziawg-go "* ]] || fail "default command printed: ${expected}"
pass "default command: ${expected%%$'\n'*}"

docker run --rm "${image}" awg --version >/dev/null || fail "awg --version"
pass "awg runs"

key_a=$(docker run --rm "${image}" awg genkey)
key_b=$(docker run --rm "${image}" awg genkey)
pub_a=$(docker run --rm -i "${image}" awg pubkey <<< "${key_a}")
pub_b=$(docker run --rm -i "${image}" awg pubkey <<< "${key_b}")

docker network create --subnet 172.31.250.0/24 "${network}" >/dev/null

# Junk packets and header/size obfuscation must match on both ends; a mismatch
# (or a tools/daemon UAPI disagreement on any of these keys) stops the handshake.
obfuscation='Jc = 4
Jmin = 40
Jmax = 70
S1 = 15
S2 = 20
H1 = 1234567891
H2 = 1234567892
H3 = 1234567893
H4 = 1234567894'

start_peer() {
    local name=$1 ip=$2 tunnel_ip=$3 key=$4 peer_pub=$5 peer_ip=$6 peer_tunnel_ip=$7
    docker run -d --name "${run_id}-${name}" --network "${network}" --ip "${ip}" \
        --cap-add NET_ADMIN --device /dev/net/tun \
        "${image}" sleep infinity >/dev/null
    docker exec -i "${run_id}-${name}" sh -c 'umask 077 && mkdir -p /etc/amnezia/amneziawg && cat > /etc/amnezia/amneziawg/awg0.conf' <<EOF
[Interface]
PrivateKey = ${key}
Address = ${tunnel_ip}/24
ListenPort = 51820
${obfuscation}

[Peer]
PublicKey = ${peer_pub}
Endpoint = ${peer_ip}:51820
AllowedIPs = ${peer_tunnel_ip}/32
PersistentKeepalive = 1
EOF
    docker exec "${run_id}-${name}" awg-quick up awg0 || fail "awg-quick up on ${name}"
}

start_peer a 172.31.250.10 10.99.0.1 "${key_a}" "${pub_b}" 172.31.250.11 10.99.0.2
start_peer b 172.31.250.11 10.99.0.2 "${key_b}" "${pub_a}" 172.31.250.10 10.99.0.1
pass "awg-quick brought up both ends"

docker exec "${run_id}-a" awg show awg0 | grep -q 'jc: 4' \
    || fail "obfuscation settings not applied: $(docker exec "${run_id}-a" awg show awg0)"
pass "obfuscation settings reached the daemon"

docker exec "${run_id}-a" ping -c 3 -W 2 10.99.0.2 >/dev/null \
    || fail "no traffic across the tunnel: $(docker exec "${run_id}-a" awg show awg0)"
pass "ping across the tunnel"

handshake=$(docker exec "${run_id}-b" awg show awg0 latest-handshakes | awk '{ print $2 }')
[[ ${handshake} =~ ^[1-9][0-9]*$ ]] || fail "no handshake recorded on b"
pass "handshake recorded on both ends"

docker exec "${run_id}-a" awg-quick down awg0 || fail "awg-quick down"
pass "awg-quick down"
