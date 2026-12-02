# Registers a scheduled task matching "DCU Results.xml".
# Run this script in an elevated PowerShell session if required by local policy.

[CmdletBinding()]
param(
    [string]$TaskName = 'DCU Results',
    [string]$ScriptPath = 'C:\ProgramData\DCUResultsReg.ps1',
    [datetime]$StartBoundary = (Get-Date -Hour 23 -Minute 20 -Second 28 -Millisecond 0),
    [switch]$ReplaceExisting
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Ensure this registration script itself is running elevated.
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    $registrationScriptPath = $MyInvocation.MyCommand.Path
    $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$registrationScriptPath`"")

    if ($TaskName) { $arguments += @('-TaskName', "`"$TaskName`"") }
    if ($ScriptPath) { $arguments += @('-ScriptPath', "`"$ScriptPath`"") }
    if ($StartBoundary) { $arguments += @('-StartBoundary', "`"$($StartBoundary.ToString('o'))`"") }
    if ($ReplaceExisting) { $arguments += '-ReplaceExisting' }

    Start-Process -FilePath 'powershell.exe' -ArgumentList $arguments -Verb RunAs
    exit
}

if (-not (Test-Path -LiteralPath $ScriptPath)) {
    Write-Warning "The action script does not currently exist: $ScriptPath"
}

$action = New-ScheduledTaskAction `
    -Execute 'powershell.exe' `
    -Argument ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $ScriptPath)

# Daily, every 1 day; the XML's original start time is 23:20:28.
$trigger = New-ScheduledTaskTrigger `
    -Daily `
    -DaysInterval 1 `
    -At $StartBoundary

# InteractiveToken + HighestAvailable, matching the XML principal.
$currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal = New-ScheduledTaskPrincipal `
    -UserId $currentUser `
    -LogonType Interactive `
    -RunLevel Highest

$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew

# Set properties after creation for compatibility across Windows PowerShell versions.
$settings.DisallowStartIfOnBatteries = $true
$settings.StopIfGoingOnBatteries = $true
$settings.AllowHardTerminate = $true
$settings.StartWhenAvailable = $false
$settings.RunOnlyIfNetworkAvailable = $false
$settings.ExecutionTimeLimit = 'PT72H'
$settings.Priority = 7

# Match additional XML settings not exposed consistently by the cmdlet switches.
$settings.IdleSettings.StopOnIdleEnd = $true
$settings.IdleSettings.RestartOnIdle = $false
$settings.AllowDemandStart = $true
$settings.Enabled = $true
$settings.Hidden = $true
$settings.RunOnlyIfIdle = $false
$settings.DisallowStartOnRemoteAppSession = $false
$settings.WakeToRun = $false
$settings.UseUnifiedSchedulingEngine = $true

$task = New-ScheduledTask `
    -Action $action `
    -Trigger $trigger `
    -Principal $principal `
    -Settings $settings `
    -Description 'Runs the DCU results update script daily.'

$existing = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($existing -and -not $ReplaceExisting) {
    throw "A task named '$TaskName' already exists. Re-run with -ReplaceExisting to replace it."
}

Register-ScheduledTask `
    -TaskName $TaskName `
    -InputObject $task `
    -Force:$ReplaceExisting | Out-Null

Write-Host "Scheduled task '$TaskName' registered for $currentUser." -ForegroundColor Green
