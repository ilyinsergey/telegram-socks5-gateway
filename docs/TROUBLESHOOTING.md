# Troubleshooting

Collect diagnostics without exposing secrets:

- OS release and kernel version
- ip -brief address
- ip route
- docker compose ps
- Sanitized container logs
- ss -lntp

Never paste private keys, complete VPN profiles, SOCKS5 passwords, or access tokens into issues or public discussions.

A running container does not prove that the SOCKS5 connection exits through the VPN. Test the observed public egress IP and verify requests fail when the tunnel is stopped.
