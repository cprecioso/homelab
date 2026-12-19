# laliga-warp

Tailscale subnet router that advertises the IPs currently blocked in Spain because of LaLiga (from [hayahora.futbol](https://hayahora.futbol)) and sends their traffic through Cloudflare WARP. Routes are refreshed every 2 minutes and withdrawn when nothing is blocked or WARP is down.

## Setup

1. Merge this into the tailnet policy file **before** the first login, so that routes are approved automatically:

   ```json
   "tagOwners": { "tag:laliga-warp": ["autogroup:admin"] },
   "autoApprovers": {
     "routes": {
       "0.0.0.0/1": ["tag:laliga-warp"],
       "128.0.0.0/1": ["tag:laliga-warp"]
     }
   }
   ```

   If the policy isn't allow-all, also grant your users access to the blocked IPs.

2. In Coolify, add a resource from this public repository: build pack Docker Compose, base directory `/laliga-warp`, no domain.
3. Deploy, then open the login URL shown in the logs (or set `TS_AUTHKEY` to a key tagged `tag:laliga-warp`).

Linux clients must opt in with `tailscale set --accept-routes`.

## Limitations

- IPv4 only, like the source list.
- Expect up to a few minutes of delay when a block starts.
