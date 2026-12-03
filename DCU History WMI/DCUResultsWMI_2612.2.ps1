<#
.SYNOPSIS
    Collects historical update events from Dell Command | Update (DCU).

.DESCRIPTION
    Queries the local Dell WMI provider using Get-CimInstance.
    Converts numeric event, component, and return codes into readable text,
    then displays the results in a table in the PowerShell console.

    This script is read-only. It does not write to the registry, create
    files, install updates, or restart the computer.

.EXAMPLE
    .\DCUResultsWMI_Commented.ps1

    Displays the update history available from the local Dell WMI provider.

.OUTPUTS
    A formatted console table containing the following columns:

    ComputerName   - Name of the local computer.
    UpdateID       - Dell software release ID.
    Component      - Type of update (BIOS, Driver, Firmware, etc.).
    EventStatus    - Description of the update event.
    ReturnCode     - Readable execution return code.
    Successful     - True when the execution return code is 0.
    RebootRequired - True when the execution return code is 2, 6, or 9.

.NOTES
    Author: Skip Braun
    Version: 2612.2

    This script is provided solely as an illustrative example and is not an
    officially supported Dell production script. It has not been validated,
    tested, or approved for production use. You assume full responsibility
    for reviewing, testing, adapting, and validating this script in a
    non-production environment before deployment.
    Use in production is at your own risk and may result in unexpected
    behavior, data loss, system impact, or service disruption.
    No warranty or support is provided.
#>

# ============================================================================
# SECTION 1: INITIALIZE THE SCRIPT
# ============================================================================

# Clear the PowerShell console to make the results easier to read.
# This does not clear any Dell update history.
Clear-Host

# WMI (Windows Management Instrumentation) exposes management information
# through namespaces and classes. A namespace is similar to a folder that
# contains related management classes.
#
# This Dell-specific namespace contains the platform update event information.
$Namespace = 'root\Dell\PlatformUpdateEvents'


# ============================================================================
# SECTION 2: DEFINE LOOKUP TABLES
# ============================================================================

# Dell returns several properties as numeric codes rather than readable text.
# PowerShell hash tables (@{}) allow us to translate each numeric key into
# its corresponding description without writing a series of IF statements.
#
# Example: $ComponentTypes[2] returns 'Driver'.
$ComponentTypes = @{
    1 = 'BIOS'
    2 = 'Driver'
    3 = 'Firmware'
    4 = 'Applications'
    5 = 'Utilities'
}

# Translate the numeric event type into a description of what occurred.
$EventTypes = @{
    0 = 'Update Completed'
    1 = 'Update Failed'
    2 = 'BIOS Updated'
}

# Translate execution return codes into readable status descriptions.
# These are the mappings used by the original script.
# An unmapped numeric code will produce an empty lookup result.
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


# ============================================================================
# SECTION 3: RETRIEVE DELL UPDATE EVENTS
# ============================================================================

# A try/catch block allows the script to handle terminating errors and display
# a useful error message instead of leaving the failure unexplained.
try {
    # Get-CimInstance retrieves instances of the specified WMI class.
    # No remote computer is specified, so the query runs against the local PC.
    #
    # -Namespace   : Location of the Dell WMI provider.
    # -ClassName   : Class containing the update event records.
    # -ErrorAction : Stop on an error and transfer control to the catch block.
    #
    # The backtick (`) at the end of a line continues the command on the
    # next line. Do not add spaces after a continuation backtick.
    $Events = Get-CimInstance `
        -Namespace $Namespace `
        -ClassName 'UpdateEvents' `
        -ErrorAction Stop

    # If the query returns no records, display an informational message
    # and exit the script without attempting to process an empty result.
    if (-not $Events) {
        Write-Host "No update events found." -ForegroundColor Yellow
        exit
    }


    # ========================================================================
    # SECTION 4: CONVERT RAW EVENTS INTO READABLE RESULTS
    # ========================================================================

    # The foreach loop processes each event individually.
    # Each custom object emitted by the loop is collected in $Results.
    $Results = foreach ($Event in $Events) {

        # Convert the raw return code to an integer so that it matches the
        # numeric keys in the lookup table, then retrieve its description.
        $ReturnCode = $ReturnCodes[[int]$Event.ExecutionReturnCode]

        # PSCustomObject creates a structured PowerShell record with named
        # properties. Each record represents one Dell update event.
        [PSCustomObject]@{
            # Read the local computer name from a Windows environment variable.
            ComputerName   = $env:COMPUTERNAME

            # Retrieve the Dell software release ID from the event.
            UpdateID       = $Event.SWBReleaseID

            # Translate the numeric component and event types.
            Component      = $ComponentTypes[[int]$Event.ComponentType]
            EventStatus    = $EventTypes[[int]$Event.EventType]

            # Use the readable return code obtained above.
            ReturnCode     = $ReturnCode

            # -eq means "equals". This expression returns True only for
            # return code 0, following the original script's success criteria.
            Successful     = ($Event.ExecutionReturnCode -eq 0)

            # -in checks whether a value appears in a list.
            # Codes 2, 6, and 9 are flagged as requiring a reboot by this script.
            # This is based on the historical event, not a live reboot check.
            RebootRequired = ($Event.ExecutionReturnCode -in 2, 6, 9)
        }
    }


    # ========================================================================
    # SECTION 5: DISPLAY THE RESULTS
    # ========================================================================

    # The pipeline (|) passes the result objects to Format-Table.
    # -AutoSize adjusts column widths to fit the displayed values.
    # Format-Table is intended for display, not for exporting structured data.
    $Results | Format-Table -AutoSize
}
catch {
    # ========================================================================
    # SECTION 6: HANDLE ERRORS
    # ========================================================================

    # $_ represents the current error record inside the catch block.
    # Exception.Message provides the underlying error description.
    #
    # If the query fails, verify that the Dell WMI namespace and UpdateEvents
    # class exist on the computer and that the account has permission to
    # query them. A missing provider is different from an empty event history.
    Write-Error "Unable to read Dell update events: $($_.Exception.Message)"
}
