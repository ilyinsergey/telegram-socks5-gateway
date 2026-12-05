# Backup and restore

Backups may contain VPN private keys and SOCKS5 credentials. Treat them as highly sensitive secrets.

Store backups outside the public repository, encrypt them at rest, restrict access, and periodically test restoration on a non-production host.

The current backup script is a prototype. Do not treat its output as a complete disaster-recovery solution.
