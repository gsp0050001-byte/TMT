#Requires -RunAsAdministrator
$ErrorActionPreference='Stop'
$dir='C:\ProgramData\TMT-CIO'
$helper="$PSScriptRoot\..\..\backend\TMT-Premiums.mjs"
& "$dir\node.exe" --check $helper
if ($LASTEXITCODE) {throw 'Premium import helper check failed'}
& "$PSScriptRoot\NseFeed.ps1"
Copy-Item -LiteralPath $helper -Destination "$dir\TMT-Premiums.mjs" -Force
& "$dir\node.exe" -e "fetch('http://127.0.0.1:17321/live?day=2026-12-24&premium=1',{signal:AbortSignal.timeout(15000)}).then(r=>r.json()).then(d=>{if(d.items?.length!==2||!d.items.every(i=>i.frames.every(f=>f.length===4)))process.exitCode=1;else console.log('History response checked. Frames:',d.items.map(i=>i.frames.length))})"
if ($LASTEXITCODE) {throw 'Premium response check failed. See backup path above.'}
Write-Output 'ATM premium update installed. Historical import is optional.'
