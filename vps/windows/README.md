# TMT CIO on an existing AWS Windows Server

This package is for a 64-bit Windows Server supported by Node.js 24. No IIS, Docker, public port, security group or system Node changes are required. Use a private administrator terminal. Check the source before running. Respect your Windows script execution policy. If your organization requires signing, have the administrator sign the reviewed script.

1. Extract the entire ZIP. Download a current Windows x64 ZIP for Node 24 LTS from https://nodejs.org/en/download/archive and verify the published checksum. Extract its contents into vps\windows\node so node.exe, npm.cmd and node_modules are directly inside node.
2. Open Administrator PowerShell in vps\windows and run the commands below individually. Save the private tmt_ device code shown once at installation. Never send terminal output containing it. Use the hidden prompt for a current Upstox token. Repeat Token after expiry.

       .\TMT.ps1 Install
       .\TMT.ps1 Token
       .\TMT.ps1 Check

3. The task TMT-CIO-Backend uses Windows Local Service and runs at startup. It listens only on 127.0.0.1:17321. Check should show Running and ok=True. This verifies the process only. Protect C:\ProgramData\TMT-CIO\private.json separately from the encrypted data directory. Local Service is a shared Windows identity. Use a separate machine if other services under this identity are untrusted. Keep the bundled node.exe updated with supported Node 24 security patches.
4. Optional private phone access without a domain. If permitted by your server network policy, install Tailscale on Windows and Android from https://tailscale.com/download and join your private network. Check existing VPN, DNS and RDP routing before enabling it. Keep an independent AWS recovery path. Enable MagicDNS and HTTPS certificates. Restrict network access to your authorized devices. Certificate names appear in public transparency logs.

       tailscale serve status

   Only if the Tailscale HTTPS port 8443 is unused, run

       tailscale serve --bg --https=8443 http://127.0.0.1:17321

   Never reset an existing Serve configuration or enable public Funnel. Do not open 17321 or 8443 publicly. Use the resulting https://machine.network.ts.net:8443 address without a path in TMT CIO 1.2.2 Settings > Upstox. Enter the tmt_ code. Verify /health over HTTPS on the phone and compare quotes during market hours. No mobile app registration is required. Tailscale must stay connected for this option.

To pause only this backend use Stop-ScheduledTask -TaskName TMT-CIO-Backend. Do not run the Linux setup script on this machine.
