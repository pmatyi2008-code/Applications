# Homelab Station

A macOS control panel for Linux machines. Check host resources, inspect containers and manage Docker Compose projects from a single Electron window. Start in demo mode to explore the interface without connecting to a machine.

## Quick start

Install a current Node.js LTS release with npm. From this folder, run the following.

```sh
npm ci
npm test
npm run dev
```

Choose the demo, then add a server you administer. Enter the SSH host, port and username, check the host fingerprint and choose your authentication method. Container features require Docker and Compose v2 on the remote host. Review the target server before restarting services or scheduling a shutdown.

## Build and troubleshoot

Run `npm run build` for TypeScript checks and the Vite build. Run `npm run dist` on Apple Silicon to generate a macOS disk image in `release/`. Local builds require separate Apple signing and notarization for wider distribution.

If a host is unreachable, verify the SSH connection in Terminal first. If only containers are missing, confirm the remote user has permission to run `docker compose version`. Keep private keys, SSH settings and host inventories outside the repository.
