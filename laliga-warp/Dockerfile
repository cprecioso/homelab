# syntax=docker/dockerfile:1

FROM docker.io/tailscale/tailscale:v1.106.6

RUN apk add --no-cache curl jq nftables wireguard-tools-wg

COPY --link ./entrypoint.sh /usr/local/bin/entrypoint.sh

HEALTHCHECK --interval=1m --start-period=2m \
  CMD tailscale status > /dev/null && curl -fsS -m 10 --interface warp https://1.1.1.1/cdn-cgi/trace | grep -q '^warp=on'

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
