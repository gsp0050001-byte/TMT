# TMT CIO on a dedicated Linux VPS

For a stable public IPv4 without a domain, this setup uses the third-party wildcard DNS service sslip.io. The IP and hostname will be public. DNS availability and certificate issuance depend on external providers. Use a domain you control for long-term operation. Stop using the old hostname if you release the IP.

Use a trusted private VPS terminal with Docker Engine, Docker Compose v2 with --wait, Bash, Python 3, openssl, curl, getent, ss and sha256sum. Allow inbound TCP 80 and 443 and outbound HTTPS and WebSockets. Keep SSH access restricted. Never publish port 3001. If another service uses 80 or 443, stop here and integrate with the existing reverse proxy separately.

From the extracted package or repository root, replace PUBLIC_IPV4 with your VPS address.

```bash
cd vps
bash setup.sh init PUBLIC_IPV4
bash setup.sh start
bash setup.sh check
bash setup.sh token
```

Save the displayed HTTPS address and one-time display of the private device code in a password manager. Keep the private .env.private file backed up separately from the market volume. Never share terminal output containing secrets. Wait for HTTPS issuance and retry check if needed. The check confirms routing and anonymous access rejection only. Enter the Upstox token only at the hidden token prompt. Repeat the token command after expiry. This standalone configuration exposes only /health and /live and does not expose admin OAuth routes.

On Android 1.2.2 use Settings → Upstox → HTTPS server address and Read-only device code → Connect live feed. Verify quotes against Upstox during market hours. Run docker compose ps for status. Do not delete volumes or rerun init when updating. Use bash setup.sh start to rebuild after a source update.
