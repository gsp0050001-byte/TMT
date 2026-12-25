#Requires -RunAsAdministrator
param([switch]$EnableDeviceHistory)
$ErrorActionPreference='Stop'
if (!$EnableDeviceHistory) {throw 'Use -EnableDeviceHistory to grant paired read-only devices access to stored index sessions.'}
$dir='C:\ProgramData\TMT-CIO'
$task='TMT-CIO-Backend'
$files=@{ 'server.mjs'="$PSScriptRoot\..\..\backend\server.mjs"; 'local.mjs'="$PSScriptRoot\local.mjs" }
foreach ($file in $files.Values) {
    & "$dir\node.exe" --check $file
    if ($LASTEXITCODE) {throw 'Source check failed'}
}
if (!(Test-Path "$dir\private.json")) {throw 'Existing TMT installation required'}
$backup=Join-Path $dir ('backup-'+[guid]::NewGuid())
New-Item -ItemType Directory -Path $backup | Out-Null
foreach ($name in $files.Keys) {Copy-Item "$dir\$name" $backup}
$marker="$dir\device-history.enabled"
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
            Write-Output 'TMT backend healthy. Test a recorded date in the app.'
            return
        }
    }
    throw 'Startup failed'
} catch {
    Stop-TmtBackend
    foreach ($name in $files.Keys) { Copy-Item "$backup\$name" $dir -Force }
    if (!$prior -and (Test-Path $marker)) {Remove-Item -LiteralPath $marker}
    Start-ScheduledTask -TaskName $task
    throw
}
