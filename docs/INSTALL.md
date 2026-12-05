# Installation (draft)

This document is a planning checklist, not a production installation procedure yet.

Target platform: Ubuntu Server 24.04.

Before installation:
1. Confirm the server has a stable management path and console access.
2. Export a dedicated AmneziaWG client profile for this internal server.
3. Store the profile securely; do not upload it to GitHub.
4. Confirm the approved enterprise source subnets and internal bind address.
5. Confirm the chosen SOCKS5 implementation and exact image configuration format.

The installer must not be used in production until VPN connectivity, SOCKS5 authentication, remote DNS, subnet restrictions, and fail-closed behavior have all been tested.
