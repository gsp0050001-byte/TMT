# TMT CIO 1.2.2 • Private Upstox feed

Use this service only with an authorized Upstox account and devices entitled to receive the data. Do not expose a public quote relay. The APK works in labeled sample mode until a device connects.

## Configure a private server

1. Use a Node 24 host with persistent storage, HTTPS and support for long-running responses and outbound WebSockets. Run one instance per broker account. From the source directory run `cd backend` and `npm ci --omit=dev --ignore-scripts`.
2. Run `node pair.mjs` on a trusted private terminal once per phone. Keep the first line's tmt_ code in a password manager. Store the second line's SHA-256 digest as the server variable `MARKET_DEVICE_HASHES`. Use comma-separated digests for multiple devices. Never log Authorization headers. Remove a digest and restart to revoke a phone.
3. For standalone use, follow the encrypted storage instructions below using a current token from your own authorized [Upstox developer app](https://account.upstox.com/developer/apps). Leave all Supabase variables unset. Do not copy example Supabase values. Replace expired tokens on the server and restart. The app cannot renew a broker session.
4. Alternatively, existing admin deployments can enable the same vault key, skip manual token import, retain their server OAuth configuration and use POST /admin/login with an authorized admin session. Open the returned URL to approve Upstox. Register the exact HTTPS PUBLIC_ORIGIN followed by /oauth/callback in Upstox. Keep the client secret on the server. The phone code cannot authorize the broker.
5. Set DB_PATH to a private writable persistent file, e.g. /data/tmt.sqlite. Start with `npm start`. Default listener is 127.0.0.1:3001. For containers use the included Dockerfile and expose port 3001 only to the HTTPS proxy. Keep database files and secrets outside source control.
6. Serve the root host over HTTPS. Forward the Authorization header. Disable proxy buffering and caching for /live, allow long-lived connections, and limit connection counts per device. Verify /health returns {"ok":true}. This confirms server availability only.

## Connect the Android phone

Open Settings → Upstox. Enter the HTTPS origin without a path and the private tmt_ device code. Tap Connect live feed. Re-enter the code after restarting the app. Never enter an Upstox access token, API key or client secret on the phone.

During normal market hours check NIFTY, BANKNIFTY and SENSEX against the same expiry in Upstox. The server samples the latest V3 WebSocket spot once a second and requests chains for the first two available expiries every 15 seconds. Compare the separate IST timestamps, ATM ±5 OI changes, PCR and CIO. The chain uses the spot at collection time. Spot-only mode means a valid chain is unavailable. No sample chain is substituted. Replay is separate.

Access denied means the device code did not match a server digest. Reauthorize means the server needs a fresh broker session. Reconnecting means the HTTPS stream failed or timed out. Check proxy buffering and the phone clock. Closed markets and missing or stale prices do not produce live values.

## Encrypted server storage

Use a persistent private DB_PATH. Generate a 32-byte random key once with `openssl rand -hex 32` in a trusted private terminal and keep it as UPSTOX_VAULT_KEY in your host secret manager, separate from the database. Never include it in source, Android or logs. Remove UPSTOX_ACCESS_TOKEN from the service configuration before enabling the vault.

With the vault key configured, successful admin OAuth exchanges automatically replace the encrypted session. Without a vault key, OAuth sessions are memory-only. The legacy environment-token mode is mutually exclusive with the vault.

For manual import, stop the backend. In its backend directory use a private Bash terminal with the same DB_PATH, UPSTOX_VAULT_KEY and any configured UPSTOX_USER_ID and UPSTOX_CLIENT_ID injected as for the service. Do not put the token in the command itself.

```bash
set +x
read -rsp 'Upstox access token: ' broker_token
printf '\n'
printf '%s' "$broker_token" | node store-token.mjs
unset broker_token
```

Start the service. A successful import confirms storage only. Check the live market feed to verify broker access. The vault uses AES-256-GCM and binds the session to the configured broker and client IDs. The key and IDs must stay consistent across restarts. An Upstox HTTP 401 or admin disconnect clears the saved session. Expiration requires fresh authorization or another manual import. Revoke compromised tokens through Upstox.
