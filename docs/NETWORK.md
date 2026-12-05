# Network architecture

Target data path:

Enterprise application -> SOCKS5 on internal Ubuntu host -> AmneziaWG userspace tunnel -> VPS -> Internet -> Telegram Bot API.

Only traffic explicitly sent to the SOCKS5 endpoint is intended to use this gateway. The host's ordinary default route must remain unchanged unless a separately reviewed design explicitly changes it.

## Required safeguards

- Bind the SOCKS5 listener only to the intended internal interface/address in production.
- Enforce source-subnet access with a supported host/network firewall. This project does not use iptables.
- Ensure SOCKS5 authentication is enabled.
- Verify that proxy requests fail closed if the VPN tunnel is unavailable.
- Verify DNS resolution is performed through the intended tunnel (use SOCKS5 remote DNS / socks5h).
- Do not claim a host-wide kill switch unless host routing and firewall rules have been implemented and tested.

## Current status

The initial container-based prototype has not yet passed end-to-end routing, DNS-leak, or tunnel-failure tests. Do not deploy it on a production network.
