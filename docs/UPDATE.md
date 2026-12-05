# Update procedure (planned)

The intended update process is a fast-forward-only Git update followed by configuration validation and a controlled container recreation.

Before enabling automatic updates:
- Back up runtime configuration and secrets securely.
- Preserve local configuration files.
- Pin and review image versions.
- Validate the new release in a test environment.
- Verify rollback instructions.

The current update script is a prototype and is not production-approved.
