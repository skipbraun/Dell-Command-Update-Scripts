<#
.SYNOPSIS
    Collects update history from Dell Command | Update (DCU).

.DESCRIPTION
    This script reads update events recorded by Dell's WMI provider, then
    looks up additional update information in the Dell catalog files.

    The results are written to:
        C:\ProgramData\Dell\DCUResults.JSON

    The JSON file can be consumed by other scripts or reporting tools,
    including Log Analytics.

.OUTPUT
    Each update record contains:
        Component      - BIOS, Driver, Firmware, Applications, or Utilities
        ComputerName   - Name of the computer that ran this script
        Display        - Friendly name of the update
        EventStatus    - Update Completed, Update Failed, or BIOS Updated
        RebootRequired - Whether the return code indicates a reboot is needed
        RecordedAt     - Date and time this script recorded the event
        ReleaseDate    - Release date from the Dell catalog
        ReturnCode     - Text description of the DCU return code
        Successful     - True when the return code is SUCCESS (0)
        UpdateID       - Dell update Release ID
        VendorVersion  - Version supplied by the update manufacturer

.NOTES
    Author: Skip Braun
    Version: 2612.2

    This script is provided as an illustrative example. It is not an
    officially supported Dell production script and has not been validated,
    tested, or approved for production use.

    Review and test the script in a non-production environment before
    deploying it. You are responsible for validating its behavior in your
    environment. No warranty or support is provided.
#>

# Clear previous output from the PowerShell console.
# This affects only the screen; it does not delete files.
Clear-Host

# Use stricter PowerShell error checking.
# StrictMode helps identify common scripting mistakes, such as using
# variables that have not been assigned a value.
Set-StrictMode -Version Latest

# Stop the script when a command encounters a terminating error.
# The catch block near the bottom of the script will display the error.
$ErrorActionPreference = 'Stop'


# ---------------------------------------------------------------------------
# CONFIGURATION
# ---------------------------------------------------------------------------
# These paths and settings are used throughout the script.
# If your Dell installation uses different locations, review these values.

# Dell's local UpdateService temporary/catalog files.
$Source = 'C:\ProgramData\Dell\updateservice\temp*'

# Working directory where the catalog files are copied.
$Destination = 'C:\ProgramData\Dell\UpdateHistory'

# Expected location of the copied temporary catalog files.
$DirectoryPath = 'C:\ProgramData\Dell\UpdateHistory\Temp'

# WMI/CIM namespace containing Dell update event history.
$Namespace = 'root\Dell\PlatformUpdateEvents'

# Final JSON output file.
$OutputFile = 'C:\ProgramData\Dell\DCUResults.JSON'


# ---------------------------------------------------------------------------
# LOOKUP TABLES
# ---------------------------------------------------------------------------
# Dell records some values as numbers. These hash tables translate those
# numbers into descriptions that are easier for administrators to read.
#
# Example:
#     ComponentTypes[1] returns "BIOS".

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


# ---------------------------------------------------------------------------
# FUNCTION: Copy-UpdateServiceFiles
# ---------------------------------------------------------------------------
# Copies Dell's local UpdateService catalog files into a working directory.
#
# The script needs these files because the WMI update history contains an
# Update ID, while the catalog contains the friendly name, version, and
# release date associated with that ID.
#
# Parameters:
#     Source      - Location of the Dell catalog files.
#     Destination - Working directory where the files will be copied.
#
# Returns:
#     No meaningful data. The function creates/copies files or throws an error.

function Copy-UpdateServiceFiles {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Source,

        [Parameter(Mandatory)]
        [string]$Destination
    )

    # Confirm that the Dell UpdateService directory exists.
    if (-not (Test-Path -LiteralPath 'C:\ProgramData\Dell\updateservice')) {
        throw 'Dell UpdateService source directory does not exist.'
    }

    # Create the destination folder if it does not already exist.
    # -Force allows the command to run when the folder already exists.
    if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
        New-Item -Path $Destination -ItemType Directory -Force |
            Out-Null
    }

    # Copy the catalog files and any subfolders.
    # -Force overwrites existing files in the destination.
    # -ErrorAction Stop sends copy errors to the main catch block.
    Copy-Item `
        -Path $Source `
        -Destination $Destination `
        -Recurse `
        -Force `
        -ErrorAction Stop
}


# ---------------------------------------------------------------------------
# FUNCTION: Get-DellManifestPath
# ---------------------------------------------------------------------------
# Finds the catalog manifest that matches the computer's model.
#
# Dell's CatalogIndexPC.xml file contains information about different
# computer models. This function reads that XML file and looks for a
# manifest entry whose Display value contains the current computer model.
#
# Parameters:
#     Model   - Computer model reported by Windows.
#     XmlPath - Full path to CatalogIndexPC.xml.
#
# Returns:
#     The manifest path recorded in the matching XML entry.
#
# Throws:
#     An error if the index file is missing or no matching model is found.

function Get-DellManifestPath {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Model,

        [Parameter(Mandatory)]
        [string]$XmlPath
    )

    # Make sure the catalog index file exists.
    if (-not (Test-Path -LiteralPath $XmlPath -PathType Leaf)) {
        throw "Catalog index was not found: $XmlPath"
    }

    # Load the XML document so PowerShell can search its elements.
    $Xml = New-Object System.Xml.XmlDocument
    $Xml.Load($XmlPath)

    # Create a namespace manager because the Dell XML uses an XML namespace.
    # The prefix "d" is used in the XML queries below.
    $NamespaceManager = New-Object System.Xml.XmlNamespaceManager($Xml.NameTable)
    $NamespaceManager.AddNamespace('d', 'openmanage/cm/dm')

    # Find every ManifestInformation entry in the catalog index.
    $Manifests = $Xml.SelectNodes(
        '//d:ManifestInformation',
        $NamespaceManager
    )

    # Check each manifest to see whether it applies to this computer model.
    foreach ($Manifest in $Manifests) {
        $Display = $Manifest.SelectSingleNode(
            'd:Display',
            $NamespaceManager
        )

        # Compare without regard to uppercase/lowercase differences.
        if ($Display -and
            $Display.InnerText.Trim().IndexOf(
                $Model,
                [System.StringComparison]::OrdinalIgnoreCase
            ) -ge 0) {

            # Return the catalog path from the matching manifest.
            return $Manifest.GetAttribute('path')
        }
    }

    # No matching model was found, so stop processing with a useful error.
    throw "No Dell catalog manifest was found for model: $Model"
}


# ---------------------------------------------------------------------------
# FUNCTION: Import-ComponentLookup
# ---------------------------------------------------------------------------
# Reads the model-specific Dell catalog and builds a lookup table.
#
# The update history provides a Release ID. The catalog provides the
# additional information administrators want to see, such as the update
# name, vendor version, and release date.
#
# This function builds a hash table using the Release ID as its key.
#
# Parameters:
#     XmlPath - Full path to the model-specific catalog XML file.
#
# Returns:
#     A hash table containing update details indexed by Release ID.
#
# Example:
#     $ComponentLookup['F4WNV'].Display
#     Returns the friendly update name for Release ID F4WNV.

function Import-ComponentLookup {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$XmlPath
    )

    # Confirm that the catalog file exists.
    if (-not (Test-Path -LiteralPath $XmlPath -PathType Leaf)) {
        throw "Catalog XML was not found: $XmlPath"
    }

    # Read the entire XML file and convert it into an XML object.
    [xml]$Xml = Get-Content `
        -LiteralPath $XmlPath `
        -Raw `
        -ErrorAction Stop

    # Create an empty hash table to hold the update information.
    $Lookup = @{}

    # Find all SoftwareComponent entries, regardless of XML namespace.
    $Components = $Xml.SelectNodes(
        "//*[local-name()='SoftwareComponent']"
    )

    # Read the details from each software component in the catalog.
    foreach ($Component in $Components) {
        # Dell's Release ID is the value used to match catalog data
        # with the update history event.
        $ReleaseId = $Component.GetAttribute('releaseID')

        # Skip catalog entries that do not have a Release ID.
        if ([string]::IsNullOrWhiteSpace($ReleaseId)) {
            continue
        }

        # Try to read the friendly update name from the Name XML element.
        $NameNode = $Component.SelectSingleNode(
            "./*[local-name()='Name']"
        )

        # Use the Name element when available. Otherwise, use the Name
        # attribute as a fallback.
        $Display = if ($NameNode) {
            $NameNode.InnerText.Trim()
        }
        else {
            $Component.GetAttribute('Name')
        }

        # Save the information in the lookup table.
        # The Release ID is the key; the object contains the related details.
        $Lookup[$ReleaseId] = [PSCustomObject]@{
            Display       = $Display
            VendorVersion = $Component.GetAttribute('vendorVersion')
            releaseDate   = $Component.GetAttribute('releaseDate')
        }
    }

    # Return the completed lookup table to the main part of the script.
    return $Lookup
}


# ---------------------------------------------------------------------------
# FUNCTION: Remove-Folder
# ---------------------------------------------------------------------------
# Removes the temporary working folder after the script has finished.
#
# Parameters:
#     FolderPath - Full path to the folder that should be removed.
#
# Returns:
#     True when the folder is already absent or was successfully removed.
#
# IMPORTANT:
#     This function deletes the specified folder and everything inside it.
#     Make sure the configured path is correct before running the script.

function Remove-Folder {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$FolderPath
    )

    # If the folder does not exist, there is nothing to clean up.
    if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) {
        return $true
    }

    # Delete the folder, including all files and subfolders.
    Remove-Item `
        -LiteralPath $FolderPath `
        -Recurse `
        -Force `
        -ErrorAction Stop

    return $true
}


# ---------------------------------------------------------------------------
# MAIN SCRIPT
# ---------------------------------------------------------------------------
# The try/catch/finally structure controls the overall execution:
#
#     try     - Run the main work.
#     catch   - Display an error if something fails.
#     finally - Attempt to remove the temporary working folder whether
#               the script succeeds or fails.

try {

    # STEP 1: Copy Dell's local catalog files to the working directory.
    Copy-UpdateServiceFiles `
        -Source $Source `
        -Destination $Destination


    # STEP 2: Get basic information about this computer.
    #
    # Get-CimInstance queries Windows management information.
    # Win32_ComputerSystem provides the computer model.
    # Win32_BIOS provides BIOS information, including the service tag.
    #
    # The service tag is not currently included in the JSON output, but
    # the BIOS information is queried here in case it is needed later.

    $ComputerInfo = Get-CimInstance `
        -ClassName Win32_ComputerSystem `
        -ErrorAction Stop

    $BiosInfo = Get-CimInstance `
        -ClassName Win32_BIOS `
        -ErrorAction Stop

    $LocalPCModel = [string]$ComputerInfo.Model

    # Uncomment this line if you need to capture the Dell service tag.
    # $ServiceTag = [string]$BiosInfo.SerialNumber


    # STEP 3: Find the catalog manifest for this computer model.
    #
    # Join-Path combines a folder path and a file name. This is safer and
    # easier to read than manually joining paths with backslashes.

    $CatalogIndexPath = Join-Path `
        -Path $DirectoryPath `
        -ChildPath 'CatalogIndexPC.xml'

    $ManifestPath = Get-DellManifestPath `
        -Model $LocalPCModel `
        -XmlPath $CatalogIndexPath

    # Make sure the manifest lookup returned a usable path.
    if ([string]::IsNullOrWhiteSpace($ManifestPath)) {
        throw "Manifest path is empty for model: $LocalPCModel"
    }


    # STEP 4: Build the full path to the model-specific catalog XML file.
    #
    # GetFileNameWithoutExtension extracts the file name without its
    # extension. We then add .xml and combine it with the catalog folder.

    $CatalogFile = [System.IO.Path]::GetFileNameWithoutExtension(
        $ManifestPath
    ) + '.xml'

    $CatalogPath = Join-Path `
        -Path $DirectoryPath `
        -ChildPath $CatalogFile


    # STEP 5: Read the catalog and build the Release ID lookup table.
    #
    # The catalog is loaded once instead of being searched repeatedly
    # for every update event. This makes processing more efficient.

    $ComponentLookup = Import-ComponentLookup `
        -XmlPath $CatalogPath


    # STEP 6: Read the Dell update history from WMI/CIM.
    #
    # Get-CimInstance retrieves the UpdateEvents records from Dell's
    # PlatformUpdateEvents namespace.
    #
    # The @() syntax ensures that $Events is always an array. This makes
    # the event count check work consistently whether zero, one, or many
    # records are returned.

    $Events = @(Get-CimInstance `
        -Namespace $Namespace `
        -ClassName 'UpdateEvents' `
        -ErrorAction Stop)

    if ($Events.Count -eq 0) {
        Write-Host 'No update events found.' -ForegroundColor Yellow
    }


    # STEP 7: Convert each Dell event into a clean PowerShell object.
    #
    # Each event is matched to the catalog using its Release ID.
    # The resulting object contains both the event information and the
    # additional catalog details.
    #
    # [PSCustomObject] creates an object with named properties. These
    # properties become the fields in the final JSON output.

    $Results = @(
        foreach ($Event in $Events) {

            # Read the values recorded by Dell for this update event.
            $ReleaseId = [string]$Event.SWBReleaseID
            $ReturnCodeValue = [int]$Event.ExecutionReturnCode
            $ComponentTypeValue = [int]$Event.ComponentType
            $EventTypeValue = [int]$Event.EventType

            # Start with no catalog information.
            $Metadata = $null

            # If the event has a Release ID, look for its matching catalog
            # entry. The lookup table returns the update's name, version,
            # and release date.
            if (-not [string]::IsNullOrWhiteSpace($ReleaseId)) {
                $Metadata = $ComponentLookup[$ReleaseId]
            }

            # Copy catalog information into simple variables.
            # If no matching catalog entry exists, use an empty string.
            $Display = if ($Metadata) {
                [string]$Metadata.Display
            }
            else {
                ''
            }

            $VendorVersion = if ($Metadata) {
                [string]$Metadata.VendorVersion
            }
            else {
                ''
            }

            $ReleaseDate = if ($Metadata) {
                [string]$Metadata.releaseDate
            }
            else {
                ''
            }

            # Return code 0 means the operation was successful.
            $Successful = $ReturnCodeValue -eq 0

            # These return codes indicate that a reboot is required,
            # is in progress, or is pending.
            $RebootRequired = $ReturnCodeValue -in @(2, 6, 9)

            # Create one output record for this update event.
            [PSCustomObject]@{
                Component      = [string]$ComponentTypes[$ComponentTypeValue]
                ComputerName   = $env:COMPUTERNAME
                Display        = $Display
                EventStatus    = [string]$EventTypes[$EventTypeValue]
                RebootRequired = $RebootRequired
                RecordedAt     = (Get-Date).ToString('o')
                ReleaseDate    = $ReleaseDate
                ReturnCode     = [string]$ReturnCodes[$ReturnCodeValue]
                Successful     = $Successful
                UpdateID       = $ReleaseId
                VendorVersion  = $VendorVersion
            }
        }
    )


    # STEP 8: Make sure the output folder exists.
    #
    # Split-Path extracts the folder portion of the output file path.
    # New-Item creates that folder if it is missing.

    $OutputDirectory = Split-Path -Path $OutputFile -Parent

    if (-not (Test-Path -LiteralPath $OutputDirectory -PathType Container)) {
        New-Item -Path $OutputDirectory -ItemType Directory -Force |
            Out-Null
    }


    # STEP 9: Convert the results into JSON.
    #
    # JSON is a text format commonly used to exchange data between
    # applications and reporting systems.
    #
    # If there are no events, write an empty JSON array: [].
    # Otherwise, ConvertTo-Json converts the PowerShell objects into JSON.
    # -Depth 5 allows nested object properties to be included if needed.

    $JsonOutput = if ($Results.Count -eq 0) {
        '[]'
    }
    else {
        ConvertTo-Json -InputObject @($Results) -Depth 5
    }


    # STEP 10: Write the JSON data to disk.
    #
    # Set-Content creates the file or replaces its existing contents.
    # UTF8 specifies the text encoding.
    # -Force allows the file to be overwritten.

    Set-Content `
        -LiteralPath $OutputFile `
        -Value $JsonOutput `
        -Encoding UTF8 `
        -Force

    Write-Host "Dell update history written to: $OutputFile" -ForegroundColor Green

    # Return the results to the PowerShell console as well as writing
    # them to the JSON file.
    $Results
}
catch {
    # If a command in the try block fails, PowerShell runs this section.
    # $_ represents the error that was caught.
    Write-Error `
        -Message "Unable to process Dell update history: $($_.Exception.Message)"
}
finally {
    # Always attempt to remove the temporary working directory.
    # This runs whether the main script succeeds or encounters an error.

    try {
        Remove-Folder -FolderPath $Destination |
            Out-Null
    }
    catch {
        # A cleanup problem should be reported separately so the original
        # processing error is not hidden.
        Write-Warning `
            "Cleanup failed for '$Destination': $($_.Exception.Message)"
    }
}
