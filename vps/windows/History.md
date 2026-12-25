# TMT CIO 1.2.5 • Recorded dates on the existing Windows backend

This optional patch enables the current read-only device codes to request stored index observations by date. Everyone with a valid device code and network access to this server can read those sessions. Keep access private and replace exposed credentials before granting this permission. The patch changes no device codes, broker credentials, inbound rules or IIS settings.

1. Extract the entire archive on your AWS Windows server. Use a private Administrator PowerShell in the extracted folder containing the backend and vps directories. Keep a backup of your existing TMT deployment and database.
2. Run the following when a short interruption to TMT recording is acceptable, ideally outside market hours.

       .\vps\windows\History.ps1 -EnableDeviceHistory

3. The script checks both JavaScript files, backs up the existing server.mjs and local.mjs, stops only TMT-CIO-Backend, copies the two files and restarts the task. A failed health check triggers a code rollback. The existing SQLite recordings remain in place. A new session_tail table stores the last observed frame per day, index and expiry going forward.
4. Connect the phone in Settings → Upstox using the existing private HTTPS endpoint. Choose a date on which recording ran. Confirm the date, expiry and prices match the stored session. Today can show the latest earlier session after close with its actual date. Selecting an earlier date explicitly never substitutes a different day. Holiday lookup uses the public Upstox market calendar when records are missing.
5. To disable history access for paired devices, rename C:\ProgramData\TMT-CIO\device-history.enabled to device-history.disabled and restart only TMT-CIO-Backend. The ordinary feed still works.

The patch does not provide HTTPS or import unrecorded history. The original TMT health endpoint verifies the service only.
