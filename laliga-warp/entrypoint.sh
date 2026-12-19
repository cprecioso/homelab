#!/bin/sh
# Tailscale subnet router for the IPs currently blocked in Spain because of
# LaLiga. Tailnet traffic to them leaves through Cloudflare WARP.
set -eu

STATE_DIR=/var/lib/laliga-warp
FEED_URL="${FEED_URL:-https://hayahora.futbol/estado/blocked-any.txt}"
POLL_SECONDS="${POLL_SECONDS:-120}"
MAX_ROUTES="${MAX_ROUTES:-5000}"
WARP_API=https://api.cloudflareclient.com/v0a2158/reg
WARP_TABLE=100

log() { echo "[laliga-warp] $*"; }

register_warp() {
  [ -s "$STATE_DIR/warp.json" ] && return
  log "registering a new WARP device"
  umask 077
  wg genkey > "$STATE_DIR/warp.key"
  jq -n --arg key "$(wg pubkey < "$STATE_DIR/warp.key")" \
    --arg tos "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" \
    '{key: $key, tos: $tos, install_id: "", fcm_token: "", type: "Linux", locale: "en_US"}' |
    curl -fsS -m 20 -H 'Content-Type: application/json' -d @- "$WARP_API" \
      > "$STATE_DIR/warp.json.tmp"
  jq -e '.config.peers[0].public_key' "$STATE_DIR/warp.json.tmp" > /dev/null
  mv "$STATE_DIR/warp.json.tmp" "$STATE_DIR/warp.json"
}

setup_warp() {
  ip link del warp 2> /dev/null || true
  ip link add warp mtu 1280 type wireguard
  wg set warp private-key "$STATE_DIR/warp.key" \
    peer "$(jq -r '.config.peers[0].public_key' "$STATE_DIR/warp.json")" \
    endpoint "${WARP_ENDPOINT:-$(jq -r '.config.peers[0].endpoint.host' "$STATE_DIR/warp.json")}" \
    persistent-keepalive 25 allowed-ips 0.0.0.0/0
  ip addr add "$(jq -r '.config.interface.addresses.v4' "$STATE_DIR/warp.json")/32" dev warp
  ip link set warp up

  # Everything arriving from the tailnet goes to WARP or nowhere, so this node
  # never leaks to, or gives access to, the networks it sits on.
  ip route replace default dev warp table "$WARP_TABLE"
  ip route replace unreachable default metric 4096 table "$WARP_TABLE"
  for match in "iif tailscale0" "oif warp"; do
    # shellcheck disable=SC2086
    ip rule del $match 2> /dev/null || true
    # shellcheck disable=SC2086
    ip rule add $match lookup "$WARP_TABLE" priority 100
  done

  nft -f - <<'NFT'
table ip laliga_warp
delete table ip laliga_warp
table ip laliga_warp {
  chain postrouting {
    type nat hook postrouting priority srcnat; policy accept;
    oifname "warp" masquerade
  }
  chain forward {
    type filter hook forward priority mangle; policy accept;
    oifname "warp" tcp flags syn tcp option maxseg size set rt mtu
    iifname "warp" tcp flags syn tcp option maxseg size set 1240
  }
}
NFT
}

warp_ok() {
  curl -fsS -m 10 --interface warp https://1.1.1.1/cdn-cgi/trace 2> /dev/null | grep -q '^warp=on'
}

# Prints the blocked IPs as comma-separated /32s. Fails on anything suspicious.
fetch_routes() {
  # Through WARP, since the feed itself could get blocked.
  curl -fsS -m 20 --interface warp -o /tmp/feed "$FEED_URL" || return 1
  if grep -qvE '^([0-9]{1,3}(\.[0-9]{1,3}){3})?$' /tmp/feed; then
    log "feed has an unexpected format" >&2
    return 1
  fi
  if [ "$(wc -l < /tmp/feed)" -gt "$MAX_ROUTES" ]; then
    log "feed has more than $MAX_ROUTES entries" >&2
    return 1
  fi
  # Never hijack private, CGNAT (tailnet), loopback, link-local or multicast IPs.
  awk -F. 'NF == 4 && $1 <= 223 && $2 <= 255 && $3 <= 255 && $4 <= 255 &&
    $1 != 0 && $1 != 10 && $1 != 127 &&
    !($1 == 100 && $2 >= 64 && $2 <= 127) &&
    !($1 == 169 && $2 == 254) &&
    !($1 == 172 && $2 >= 16 && $2 <= 31) &&
    !($1 == 192 && $2 == 168) { print $0 "/32" }' /tmp/feed | sort -u | paste -sd, -
}

start_tailscale() {
  tailscaled --statedir="$STATE_DIR/tailscale" --socket=/var/run/tailscale/tailscaled.sock &
  TAILSCALED_PID=$!
  trap 'kill "$TAILSCALED_PID"; wait "$TAILSCALED_PID"; exit 0' TERM INT
  until tailscale status --json > /dev/null 2>&1; do
    kill -0 "$TAILSCALED_PID"
    sleep 1
  done
  # Without an auth key this prints a login URL in the logs and waits for it.
  set -- --reset --hostname="${TS_HOSTNAME:-laliga-warp}" --accept-dns=false \
    --accept-routes=false --advertise-tags="${TS_TAGS:-tag:laliga-warp}"
  if [ -n "${TS_AUTHKEY:-}" ]; then set -- "$@" --auth-key="$TS_AUTHKEY"; fi
  # In the background, so that signals are still handled while waiting for login.
  tailscale up "$@" &
  wait $!
}

mkdir -p "$STATE_DIR/tailscale" /var/run/tailscale
register_warp
setup_warp

if [ "${1:-}" = check ]; then
  warp_ok && log "WARP is up" && fetch_routes
  exit
fi

start_tailscale

current='unset'
while kill -0 "$TAILSCALED_PID" 2> /dev/null; do
  if ! warp_ok; then
    log "WARP is down, withdrawing all routes"
    next=
    setup_warp || true
  elif ! next=$(fetch_routes); then
    log "could not update the list, keeping the current routes"
    next=$current
    [ "$next" = unset ] && next=
  fi
  if [ "$next" != "$current" ] && tailscale set --advertise-routes="$next"; then
    log "advertising $(echo "$next" | tr ',' '\n' | grep -c / || true) routes"
    current=$next
  fi
  touch /tmp/last-loop
  sleep "$POLL_SECONDS" &
  wait $! || true
done
log "tailscaled exited"
exit 1
