# TMT CIO 1.2 deployment and credential checklist

## Recover the GitHub upload

A read of gsp0050001-byte/TMT reported admin and push for the account and an empty repository. Git rejected a new branch. The GitHub Contents API also rejected an ordinary README write with HTTP 403 and “Resource not accessible by integration”. This confirms the integration cannot write. The installation grant itself could not be inspected, so missing repository selection and missing write permissions cannot be distinguished here.

1. In GitHub open Settings → Applications → Installed GitHub Apps → the ChatGPT or Codex installation → Configure. For the owner gsp0050001-byte include **TMT** in Repository access. Review permissions for Contents read/write, Workflows read/write and Actions read. Accept pending permission updates if offered. A read-only app cannot be upgraded by changing the branch. Reconnect GitHub in ChatGPT Settings → Apps and refresh the Cloud environment repository selection. Never send an access token in chat.
2. In TMT → Settings → Actions → General enable Actions and allow checkout, setup-java, setup-node, upload-artifact and subosito/flutter-action. The workflow uses a read-only repository token. The permission to push workflow YAML belongs to the uploader.
3. If the connector still cannot write, download TMT-CIO.bundle. On a trusted machine with Git and GitHub CLI, authenticate as the owner in the browser and run the commands below. The bundle contains the Android and backend commits and excludes the untracked secondary website.

```sh
gh auth login --web --git-protocol https --scopes workflow
gh auth setup-git
git clone -b main TMT-CIO.bundle TMT-CIO
cd TMT-CIO
git remote set-url origin https://github.com/gsp0050001-byte/TMT.git
git ls-remote origin
```

If no refs are listed, run `git push -u origin main`. If the repository has been initialized since this report, run `git fetch origin` and check the remote default branch. For an independent new README history, create a branch from the remote default and bring in the project there. Review conflicts before committing.

```sh
git switch -c tmt-android origin/main
git merge --allow-unrelated-histories main
git push -u origin tmt-android
gh pr create --base main --head tmt-android --title "TMT CIO Android and market server" --body "Android 1.2, release pipeline and service integration"
```

Do not force push. Open Actions → TMT CIO Android → successful run → Artifacts → TMT-CIO-debug. Extract app-debug.apk. GitHub-hosted debug keys can change between runners. A different signing certificate prevents an in-place upgrade. Back up local data before removing a previous installation.

## Authentication and data

- Use only https://supabase.com/dashboard/project/nacipefgvkjoiuxqrylu for TMT CIO. The two migrations under apps/android/supabase/migrations are already applied. No service role key is needed. Copy the **publishable** key from Settings → API Keys. Supply SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY as Actions variables. The mobile build maps the latter to SUPABASE_KEY. Do not put a private key in Dart defines.
- Authentication → URL Configuration. Add exactly `com.tmtcio.app://auth-callback` for this debug build. For production set a controlled HTTPS site URL and add `https://YOUR_HOST/auth-callback`. Set Actions variable AUTH_LINK_HOST to that hostname alone. Serve /.well-known/assetlinks.json over HTTPS without redirects, using the production app signing certificate fingerprint (Play App Signing if applicable). Replace the example fingerprint.

```json
[{"relation":["delegate_permission/common.handle_all_urls"],"target":{"namespace":"android_app","package_name":"com.tmtcio.app","sha256_cert_fingerprints":["YOUR:SHA256:FINGERPRINT"]}}]
```

- Create a Google OAuth web client with redirect URI `https://nacipefgvkjoiuxqrylu.supabase.co/auth/v1/callback`. Enable Google in Supabase Authentication → Providers and enter its ID and secret there only. Configure SMTP, retain email confirmation, and test signup, verification, recovery, Google return, profile updates and logout on a phone. Do not use real customer accounts for acceptance tests.
- Capture your confirmed account UUID in Authentication → Users. Configure ADMIN_IDS on the server. Account email or editable user metadata never grants market access.

## Broker, recording and alert server

1. Run one persistent Node 24 server. In backend run `npm ci --ignore-scripts`, `npm test`, then `npm start` with environment variables from a secret manager. Alternatively build backend/Dockerfile and mount persistent encrypted storage writable by UID 1000 at /data. Keep SQLite private. For non-container deployments set DB_PATH to a private persistent absolute path. Put the server behind TLS, enforce rate limits and omit query strings, Authorization headers and request bodies from logs. Restrict ingestion to one replica and plan backups, retention and disk monitoring.
2. Use backend/deploy.env.example as a field list only. PUBLIC_ORIGIN and Actions variable MARKET_ORIGIN must match the same HTTPS origin without trailing slash. Supply the public Supabase URL and publishable key. ADMIN_IDS and MARKET_USER_IDS are comma-separated Supabase user UUIDs without spaces. Leave users empty until market-data sharing and retention rights are confirmed. A single broker account is used.
3. Create an Upstox app with exact redirect `https://YOUR_MARKET_HOST/oauth/callback`. Put UPSTOX_CLIENT_ID, UPSTOX_CLIENT_SECRET and the expected broker UPSTOX_USER_ID only in the server secret manager. The OAuth callback rejects a different account. Rebuild with MARKET_ORIGIN, sign in as the administrator and open Settings → Upstox → Authorize or renew. Return to the app and select Connect. Enable [encrypted server storage](UPSTOX.md#encrypted-server-storage) to retain broker authorization across restarts. Expiry requires fresh authorization. Calling Disconnect server feed clears that token locally. Revoke it at Upstox if necessary.
4. During an open market compare spot, timestamps, the nearest two contract dates, and each ATM ±5 previous OI with Upstox. The server uses a single V3 LTPC WebSocket and REST chains on a 15-second cycle. Clients poll the authenticated server. A receipt is not an exchange candle. The recorder retains the first observed chain in each five-minute interval only while the segment is open and spot ticks are fresh. Use Replay → Browse recordings for a selected index with at least two captured frames. Missing periods stay missing. Sample sessions remain explicitly separate. Check actual feed entitlement, segment status and baseline semantics before relying on this data.
5. Background alerts run on the backend while Android is closed. Rules store the expiry rank and PCR scope selected when saved. Confirm alert history after reconnecting and test one-shot firing with a controlled staging feed. No background alerts run without the server.

## Firebase and release signing

- Register Android package com.tmtcio.app in the dedicated Firebase project. Enable FCM HTTP v1. Put base64-encoded google-services.json in the Actions secret GOOGLE_SERVICES_BASE64. Configure FIREBASE_PROJECT_ID and Google Application Default Credentials on the server using workload identity with the Firebase Cloud Messaging API Admin role scoped to this project. Never include a service account JSON in the APK. Test permission denial, opt-in, foreground and background delivery, token rotation and logout. FCM delivery and the alert history are separate checks.
- Store the Android upload keystore offline with backups. Set Actions secrets KEYSTORE_BASE64, KEY_ALIAS, KEY_PASSWORD and STORE_PASSWORD using GitHub's secret UI. Use protected main and trusted workflow edits. Dispatch TMT CIO Android on main with release selected. The workflow signs and verifies both packages before uploading TMT-CIO-release. Ensure the version code exceeds the last Play upload. Do not use a debug certificate for release.
- Before public rollout, validate on physical ARM64 devices, check TalkBack, frame timing, Android App Links and provider outage behavior. Review privacy notices, retention, licensing and production alert delivery.
