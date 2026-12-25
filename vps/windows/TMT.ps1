#Requires -RunAsAdministrator
param([Parameter(Mandatory=$true)][ValidateSet('Install','Token','Check')] [string]$Action)
$ErrorActionPreference='Stop'
$root='C:\ProgramData\TMT-CIO'
$task='TMT-CIO-Backend'
$node=Join-Path $root 'node.exe'
function Assert-Success {
    if ($LASTEXITCODE -ne 0) { throw "Command failed ($LASTEXITCODE)" }
}
if ($Action -eq 'Install') {
    if ((Test-Path $root) -or (Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue)) { throw 'Existing TMT installation. No changes made.' }
    if (Get-NetTCPConnection -State Listen | Where-Object LocalPort -eq 17321) { throw 'Port 17321 occupied. No changes made.' }
    $runtime=Join-Path $PSScriptRoot 'node'
    $src=Join-Path $PSScriptRoot '..\..\backend'
    if (!(Test-Path "$runtime\npm.cmd") -or !(Test-Path "$src\start.mjs")) { throw 'Check the extracted folders in README.md' }
    if ((& "$runtime\node.exe" -v) -notmatch '^v24\.') {throw 'Use Node 24'}
    New-Item -ItemType Directory -Path $root | Out-Null
    & icacls.exe $root /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-19:(OI)(CI)RX'
    Assert-Success
    New-Item -ItemType Directory -Path "$root\data" | Out-Null
    & icacls.exe "$root\data" /grant:r '*S-1-5-19:(OI)(CI)M'
    Assert-Success
    Copy-Item "$runtime\node.exe","$src\package*.json","$src\*.mjs","$PSScriptRoot\local.mjs" -Destination $root
    Push-Location $root
    try {
        & "$runtime\npm.cmd" ci --ignore-scripts --omit=dev --no-audit --no-fund
        Assert-Success
        & $node local.mjs init
        Assert-Success
        $run=New-ScheduledTaskAction -Execute $node -Argument 'local.mjs' -WorkingDirectory $root
        $trigger=New-ScheduledTaskTrigger -AtStartup
        $principal=New-ScheduledTaskPrincipal -UserId 'S-1-5-19' -LogonType ServiceAccount
        $settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 5 -RestartInterval (New-TimeSpan -Minutes 1)
        Register-ScheduledTask -TaskName $task -Action $run -Trigger $trigger -Principal $principal -Settings $settings | Out-Null
        Start-ScheduledTask -TaskName $task
    } finally { Pop-Location }
} elseif ($Action -eq 'Token') {
    $secret=Read-Host 'Upstox token' -AsSecureString
    if (!$secret.Length) { throw 'Empty token' }
    Push-Location $root
    try {
        Stop-ScheduledTask -TaskName $task
        Start-Sleep -Seconds 2
        if ((Get-ScheduledTask -TaskName $task).State -eq 'Running') {throw 'TMT task is still running'}
        [System.Net.NetworkCredential]::new('', $secret).Password | & $node local.mjs token
        Assert-Success
    } finally {
        $secret.Dispose()
        Pop-Location
        Start-ScheduledTask -TaskName $task
    }
} else {
    Get-ScheduledTask -TaskName $task | Select-Object TaskName,State
    Invoke-RestMethod -Uri 'http://127.0.0.1:17321/health' -TimeoutSec 5
}
