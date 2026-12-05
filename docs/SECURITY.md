# Security baseline

- This repository is public. Never commit real AmneziaWG profiles, private keys, credentials, tokens, or populated .env files.
- Keep runtime secrets under a root-owned directory with restrictive permissions.
- Require SOCKS5 username/password authentication.
- Restrict inbound access to approved enterprise source networks.
- Do not expose port 1080 to the public Internet.
- Do not use iptables in project scripts.
- A successful container start is not proof of VPN egress or fail-closed behavior.
- Pin tested container image versions/digests before production.
