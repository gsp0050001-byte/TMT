#Requires -RunAsAdministrator
param([switch]$PublishMarketData)
$ErrorActionPreference='Stop'
if (!$PublishMarketData) {throw 'Use -PublishMarketData only with permission to distribute live and historical market data publicly.'}
$proxy='C:\ProgramData\TMT-CIO-HTTPS'
$https='TMT-CIO-HTTPS'
$source="$PSScriptRoot\Public.Caddyfile"
$rule=Get-NetFirewallRule -Name $https
if (($rule | Get-NetFirewallPortFilter).LocalPort -ne '8000') {throw 'Unexpected firewall port'}
$oldAddress=($rule | Get-NetFirewallAddressFilter).RemoteAddress
& "$proxy\caddy.exe" validate --config $source --adapter caddyfile
if ($LASTEXITCODE) {throw 'Caddy validation failed'}
$dir='C:\ProgramData\TMT-CIO'
$task='TMT-CIO-Backend'
$files=@{ 'start.mjs'="$PSScriptRoot\..\..\backend\start.mjs"; 'server.mjs'="$PSScriptRoot\..\..\backend\server.mjs"; 'local.mjs'="$PSScriptRoot\local.mjs" }
foreach ($file in $files.Values) {
    & "$dir\node.exe" --check $file
    if ($LASTEXITCODE) {throw 'Source check failed'}
}
if (!(Test-Path "$dir\private.json")) {throw 'Existing TMT installation required'}
$backup=Join-Path $dir ('backup-'+[guid]::NewGuid())
New-Item -ItemType Directory -Path $backup | Out-Null
foreach ($name in $files.Keys) {Copy-Item "$dir\$name" $backup}
Copy-Item "$proxy\Caddyfile" $backup
Write-Output "Backup $backup"
$marker="$dir\public-read.enabled"
$prior=Test-Path $marker
function Stop-TmtBackend {
    Stop-ScheduledTask -TaskName $task
    for ($i=0; $i -lt 20; $i++) {
        if ((Get-ScheduledTask -TaskName $task).State -ne 'Running') {return}
        Start-Sleep -Milliseconds 500
    }
    throw 'TMT task still running'
}
Stop-TmtBackend
try {
    foreach ($name in $files.Keys) {Copy-Item -LiteralPath $files[$name] -Destination "$dir\$name" -Force}
    if (!$prior) {New-Item -ItemType File -Path $marker | Out-Null}
    Start-ScheduledTask -TaskName $task
    for ($i=0; $i -lt 20; $i++) {
        Start-Sleep -Seconds 1
        $result=& curl.exe --noproxy '*' --max-time 2 --silent --fail http://127.0.0.1:17321/health
        if ($LASTEXITCODE -eq 0 -and ($result | ConvertFrom-Json).ok) {
            $status=& curl.exe --noproxy '*' --max-time 5 -s -o NUL -w '%{http_code}' http://127.0.0.1:17321/live?day=2025-01-01
            if ($status -ne '200') {throw 'Anonymous read test failed'}
            Stop-ScheduledTask -TaskName $https
            Start-Sleep -Seconds 3
            Copy-Item $source "$proxy\Caddyfile" -Force
            Start-ScheduledTask -TaskName $https
            Start-Sleep -Seconds 6
            $listener=Get-NetTCPConnection -State Listen -LocalPort 8000
            if ((Get-Process -Id $listener[0].OwningProcess).Path -ne "$proxy\caddy.exe") {throw 'Caddy not listening'}
            Set-NetFirewallRule -Name $https -RemoteAddress Any
            Write-Output 'Public read enabled. Check HTTPS from mobile after AWS rule update.'
            return
        }
    }
    throw 'Startup failed'
} catch {
    $ErrorActionPreference='Continue'
    Set-NetFirewallRule -Name $https -RemoteAddress $oldAddress
    Stop-ScheduledTask -TaskName $https
    Start-Sleep -Seconds 3
    Copy-Item "$backup\Caddyfile" $proxy -Force
    Start-ScheduledTask -TaskName $https
    Stop-TmtBackend
    foreach ($name in $files.Keys) { Copy-Item "$backup\$name" $dir -Force }
    if (!$prior -and (Test-Path $marker)) {Remove-Item -LiteralPath $marker}
    Start-ScheduledTask -TaskName $task
    throw
}
