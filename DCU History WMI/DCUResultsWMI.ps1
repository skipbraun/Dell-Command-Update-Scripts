<#

        .AUTHOR
        SKip Braun

        .SYNOPSIS
            Collect history Data from Dell Command | Update.

        .DESCRIPTION
            Queries the WMI provider for DCU to retrieve historical data and writes it to the assigned 
            registry location, currently set to `HKLM:\SOFTWARE\DELL\UpdateService\UpdateHistory`.

        .SWITCHES
            none.

        .OUTPUT
        The Following values are written to the screen

        ComputerName UpdateID Component    EventStatus      ReturnCode      Successful RebootRequired
        ------------ -------- ---------    -----------      ----------      ---------- --------------
        MA16250      92FH5    Driver       Update Completed SUCCESS               True          False
        MA16250      CGKCH    Applications Update Completed SUCCESS               True          False
        MA16250      4YHV8    Driver       Update Completed SUCCESS               True          False
            
            

        .NOTES
        This script is provided solely as an illustrative example and is not an officially
        supported Dell production script. It has not been validated, tested, or approved
        for production use. You assume full responsibility for reviewing, testing, adapting,
        and validating this script in a non-production environment before deployment.
        Use in production is at your own risk and may result in unexpected behavior,
        data loss, system impact, or service disruption. No warranty or support is provided.

        .Version
        2612.1
    #>

$Namespace = 'root\Dell\PlatformUpdateEvents'
$CsvPath = "$env:USERPROFILE\Desktop\DellUpdateStatus.csv"

$ComponentTypes = @{
    1 = 'BIOS'
    2 = 'Driver'
    3 = 'Firmware'
    4 = 'Applications'
    5 = 'Utilities'
}

$EventTypes = @{
    0 = 'Update Completed'
    1 = 'Update Failed'
    2 = 'BIOS Updated'
}

$ReturnCodes = @{
     0 = 'SUCCESS'
     1 = 'ERROR'
     2 = 'REBOOT_REQUIRED'
     3 = 'DEP_SOFT_ERROR'
     4 = 'DEP_HARD_ERROR'
     5 = 'PLATFORM_UNSUPPORTED'
     6 = 'REBOOTING_SYSTEM'
     7 = 'PASSWORD_REQUIRED'
     8 = 'NO_DOWNGRADE'
     9 = 'REBOOT_UPDATE_PENDING'
    10 = 'INVALID_CMDLINE_SPEC'
    11 = 'UNKNOWN_OPTION'
    12 = 'AUTHORIZATION_LEVEL'
}

try {
    $Events = Get-CimInstance `
        -Namespace $Namespace `
        -ClassName 'UpdateEvents' `
        -ErrorAction Stop

    if (-not $Events) {
        Write-Host "No update events found." -ForegroundColor Yellow
        exit
    }

    $Results = foreach ($Event in $Events) {
        $ReturnCode = $ReturnCodes[[int]$Event.ExecutionReturnCode]

        [PSCustomObject]@{
            ComputerName   = $env:COMPUTERNAME
            UpdateID       = $Event.SWBReleaseID
            Component      = $ComponentTypes[[int]$Event.ComponentType]
            EventStatus    = $EventTypes[[int]$Event.EventType]
            ReturnCode     = $ReturnCode
            Successful     = ($Event.ExecutionReturnCode -eq 0)
            RebootRequired = ($Event.ExecutionReturnCode -in 2, 6, 9)
        }
    }

    $Results | Format-Table -AutoSize


}
catch {
    Write-Error "Unable to read Dell update events: $($_.Exception.Message)"
}