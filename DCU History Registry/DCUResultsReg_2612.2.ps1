<#
.SYNOPSIS
    Collects Dell Command | Update (DCU) history and writes the results
    to the Windows Registry.

.DESCRIPTION
    This script reads update events from Dell's WMI/CIM provider, looks up
    additional update information in Dell's local catalog files, and stores
    each update as a set of registry values.

    Registry location:
        HKLM:\SOFTWARE\DELL\UpdateService\UpdateHistory

    Each update is stored in its own subkey, using the Dell Release ID.

    Example:
        HKLM:\SOFTWARE\DELL\UpdateService\UpdateHistory\F4WNV

.OUTPUT
    The script displays the update records in the PowerShell console and
    writes the following values to the Windows Registry:

        Component      - BIOS, Driver, Firmware, Applications, or Utilities
        ComputerName   - Name of the computer that ran this script
        Display        - Friendly name of the update
        EventStatus    - Update Completed, Update Failed, or BIOS Updated
        RebootRequired - Whether the return code indicates a reboot is needed
        RecordedAt     - Date and time the registry record was written
        ReleaseDate    - Release date from the Dell catalog
        ReturnCode     - Text description of the DCU return code
        Successful     - True when the return code is SUCCESS (0)
        UpdateID       - Dell update Release ID
        VendorVersion  - Version supplied by the update manufacturer

.REQUIREMENTS
    - Dell Command | Update installed, with update history available.
    - Access to Dell's local UpdateService catalog files.
    - Windows PowerShell with access to Dell's WMI/CIM provider.
    - Sufficient permissions to read the Dell catalog and write to HKLM.
      Run in an elevated PowerShell session when required.

.NOTES
    Author: Skip Braun
    Version: 2612.2 - Commented edition

    This script is provided solely as an illustrative example. It is not an
    officially supported Dell production script and has not been validated,
    tested, or approved for production use. Test it in a non-production
    environment and validate its behavior before deployment.

    Use in production is at your own risk. No warranty or support is provided.

    IMPORTANT:
    The script's output object does not currently include RecordedAt, even
    though the registry record does. This preserves the behavior of the
    supplied script. See the notes following the script for details.
#>


# ===========================================================================
# SECTION 1 - POWERSHELL SETTINGS
# ===========================================================================

# Clear previous output from the PowerShell console.
# This clears the screen only; it does not delete files or registry data.
Clear-Host

# Enable stricter error checking.
# StrictMode helps identify common scripting mistakes, such as referencing
# variables that have not been assigned a value.
Set-StrictMode -Version Latest

# Stop normal processing when a command encounters a terminating error.
# The catch block near the bottom of the script displays the error.
$ErrorActionPreference = 'Stop'


# ===========================================================================
# SECTION 2 - CONFIGURATION
# ===========================================================================
# These values control where the script finds Dell's files and where it
# stores the collected update information.
#
# If your Dell installation uses different paths, review these settings.

# Source:
#   Dell's local UpdateService temporary/catalog files.
#
# Destination:
#   Working folder where the catalog files are copied.
#
# DirectoryPath:
#   Folder where the script expects to find CatalogIndexPC.xml and the
#   model-specific catalog XML file.
#
# Namespace:
#   Dell's WMI/CIM namespace containing update event history.
#
# RegistryPath:
#   Windows Registry location where update records are stored.

$Source        = 'C:\ProgramData\Dell\updateservice\temp*'
$Destination   = 'C:\ProgramData\Dell\UpdateHistory'
$DirectoryPath = 'C:\ProgramData\Dell\UpdateHistory\Temp'
$Namespace     = 'root\Dell\PlatformUpdateEvents'
$RegistryPath  = 'HKLM:\SOFTWARE\DELL\UpdateService\UpdateHistory'


# ===========================================================================
# SECTION 3 - LOOKUP TABLES
# ===========================================================================
# Dell records some event details as numbers. These hash tables translate
# those numbers into descriptions that are easier for administrators to read.
#
# A hash table stores information as key/value pairs.
# For example:
#     $ComponentTypes[1] returns "BIOS".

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


# ===========================================================================
# SECTION 4 - FUNCTIONS
# ===========================================================================
# Functions are reusable blocks of PowerShell code.
# They keep the main part of the script shorter and make individual tasks
# easier to understand and troubleshoot.


# ---------------------------------------------------------------------------
# FUNCTION: Copy-UpdateServiceFiles
# ---------------------------------------------------------------------------
# Copies Dell's local UpdateService catalog files into a working folder.
#
# WHY THIS IS NEEDED:
#   Dell's update history contains a Release ID. The catalog contains
#   additional details for that ID, such as the friendly update name,
#   manufacturer version, and release date.
#
# PARAMETERS:
#   Source      - Location of Dell's catalog files.
#   Destination - Working folder where the files will be copied.
#
# RESULT:
#   Creates the destination folder if necessary and copies the catalog files.
#   The function does not return a report or other data.

function Copy-UpdateServiceFiles {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Source,

        [Parameter(Mandatory)]
        [string]$Destination
    )

    # Confirm that Dell's UpdateService source folder exists.
    if (-not (Test-Path -LiteralPath 'C:\ProgramData\Dell\updateservice')) {
        throw 'Dell UpdateService source directory does not exist.'
    }

    # Create the working folder if it does not already exist.
    # Out-Null prevents New-Item from displaying its normal output.
    if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
        New-Item -Path $Destination -ItemType Directory -Force |
            Out-Null
    }

    # Copy the catalog files and subfolders into the working folder.
    # -Force overwrites files that already exist.
    # -Recurse includes files in subfolders.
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
# Finds the catalog manifest that matches this computer's model.
#
# WHY THIS IS NEEDED:
#   Dell maintains catalog information for different computer models.
#   This function reads CatalogIndexPC.xml and finds the manifest entry
#   whose Display value matches the current computer model.
#
# PARAMETERS:
#   Model   - Computer model reported by Windows.
#   XmlPath - Full path to CatalogIndexPC.xml.
#
# RETURNS:
#   The manifest path recorded in the matching XML entry.
#
# ERRORS:
#   Throws an error if the index file is missing or no matching model
#   is found.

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

    # The Dell XML file uses an XML namespace.
    # The namespace manager lets us search using the short prefix "d".
    $NamespaceManager = New-Object System.Xml.XmlNamespaceManager($Xml.NameTable)
    $NamespaceManager.AddNamespace('d', 'openmanage/cm/dm')

    # Find all ManifestInformation entries in the catalog index.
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

        # Compare the model names without regard to uppercase/lowercase.
        # IndexOf returns -1 when the model text is not found.
        if ($Display -and
            $Display.InnerText.Trim().IndexOf(
                $Model,
                [System.StringComparison]::OrdinalIgnoreCase
            ) -ge 0) {

            # Return the path attribute from the matching manifest.
            return $Manifest.GetAttribute('path')
        }
    }

    # No matching model was found.
    throw "No Dell catalog manifest was found for model: $Model"
}


# ---------------------------------------------------------------------------
# FUNCTION: Import-ComponentLookup
# ---------------------------------------------------------------------------
# Reads the model-specific Dell catalog and creates a lookup table.
#
# WHY THIS IS NEEDED:
#   The update history provides a Release ID. The catalog provides additional
#   information about that update, including its friendly name, vendor
#   version, and release date.
#
# PARAMETER:
#   XmlPath - Full path to the model-specific catalog XML file.
#
# RETURNS:
#   A hash table indexed by Release ID.
#
# EXAMPLE:
#   $ComponentLookup['F4WNV'].Display
#   Returns the friendly name for the update with Release ID F4WNV.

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

        # Dell's Release ID is used to match catalog information to history.
        $ReleaseId = $Component.GetAttribute('releaseID')

        # Skip entries that do not have a Release ID.
        if ([string]::IsNullOrWhiteSpace($ReleaseId)) {
            continue
        }

        # Try to read the friendly update name from the Name XML element.
        $NameNode = $Component.SelectSingleNode(
            "./*[local-name()='Name']"
        )

        # Use the Name element when available.
        # Otherwise, use the Name attribute as a fallback.
        $Display = if ($NameNode) {
            $NameNode.InnerText.Trim()
        }
        else {
            $Component.GetAttribute('Name')
        }

        # Store the update details under its Release ID.
        # The Release ID becomes the hash table key.
        $Lookup[$ReleaseId] = [PSCustomObject]@{
            Display       = $Display
            VendorVersion = $Component.GetAttribute('vendorVersion')
            releaseDate   = $Component.GetAttribute('releaseDate')
        }
    }

    # Return the completed lookup table to the main script.
    return $Lookup
}


# ---------------------------------------------------------------------------
# FUNCTION: Remove-Folder
# ---------------------------------------------------------------------------
# Removes the temporary working folder after the script has finished.
#
# PARAMETER:
#   FolderPath - Full path to the folder that should be removed.
#
# RETURNS:
#   True if the folder was already absent or was successfully removed.
#
# IMPORTANT:
#   This deletes the specified folder and everything inside it.
#   Verify the configured folder path before running the script.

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

    # Delete the folder and all files and subfolders inside it.
    Remove-Item `
        -LiteralPath $FolderPath `
        -Recurse `
        -Force `
        -ErrorAction Stop

    return $true
}


# ---------------------------------------------------------------------------
# FUNCTION: ConvertTo-SafeRegistryName
# ---------------------------------------------------------------------------
# Makes an update ID safe to use as a Windows Registry subkey name.
#
# PARAMETER:
#   Value - The original Dell update ID.
#
# RETURNS:
#   The ID with certain special characters replaced by underscores.
#   If the ID is empty, returns "UnknownUpdate".

function ConvertTo-SafeRegistryName {
    param (
        [AllowNull()]
        [string]$Value
    )

    # Use a default name if Dell did not provide an update ID.
    if ([string]::IsNullOrWhiteSpace($Value)) {
        return 'UnknownUpdate'
    }

    # Replace characters that should not be used in this registry key name.
    return ($Value -replace '[\/:*?"<>|]', '_')
}


# ---------------------------------------------------------------------------
# FUNCTION: Write-RegistryProperties
# ---------------------------------------------------------------------------
# Creates or updates the registry values for one Dell update event.
#
# PARAMETERS:
#   Path       - Registry key where this update's information will be saved.
#   Properties - Hash table containing the registry value names and data.
#
# REGISTRY VALUE TYPES:
#   Successful and RebootRequired are stored as DWORD values (0 or 1).
#   All other properties are stored as strings.
#
# NOTE:
#   -Force creates a value if it does not exist or replaces its existing
#   value. If the same Release ID is processed again, its registry values
#   are updated rather than saved as a separate historical event.

function Write-RegistryProperties {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [hashtable]$Properties
    )

    # Create the registry key if it does not already exist.
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        New-Item -Path $Path -ItemType Directory -Force |
            Out-Null
    }

    # Write each item in the Properties hash table as a registry value.
    foreach ($Property in $Properties.GetEnumerator()) {

        # Store Boolean-style values as DWORDs (0 or 1).
        # Store descriptive information as strings.
        $PropertyType = if (
            $Property.Name -in @('Successful', 'RebootRequired')
        ) {
            'DWord'
        }
        else {
            'String'
        }

        New-ItemProperty `
            -Path $Path `
            -Name $Property.Name `
            -Value $Property.Value `
            -PropertyType $PropertyType `
            -Force |
            Out-Null
    }
}


# ===========================================================================
# SECTION 5 - MAIN SCRIPT
# ===========================================================================
# This section coordinates the functions above.
#
# The overall sequence is:
#   1. Copy Dell's catalog files.
#   2. Identify the computer model.
#   3. Find and load the correct Dell catalog.
#   4. Confirm that the registry destination exists.
#   5. Read Dell update history.
#   6. Look up each update and write its details to the registry.
#   7. Display the collected records.
#   8. Remove the temporary working directory.
#
# try     - Runs the main processing steps.
# catch   - Displays an error if a processing step fails.
# finally - Attempts cleanup whether processing succeeds or fails.

try {

    # -----------------------------------------------------------------------
    # STEP 1 - COPY DELL CATALOG FILES
    # -----------------------------------------------------------------------

    Copy-UpdateServiceFiles `
        -Source $Source `
        -Destination $Destination


    # -----------------------------------------------------------------------
    # STEP 2 - GET COMPUTER INFORMATION
    # -----------------------------------------------------------------------
    # Get-CimInstance queries Windows management information.
    #
    # Win32_ComputerSystem provides the computer model.
    # Win32_BIOS provides BIOS information, including the service tag.
    #
    # The service tag is queried but is not currently used in the output.
    # The original script included this query, so it is retained here.

    $ComputerInfo = Get-CimInstance `
        -ClassName Win32_ComputerSystem `
        -ErrorAction Stop

    $BiosInfo = Get-CimInstance `
        -ClassName Win32_BIOS `
        -ErrorAction Stop

    $LocalPCModel = [string]$ComputerInfo.Model

    # Uncomment this line if you need to capture the Dell service tag.
    # $ServiceTag = [string]$BiosInfo.SerialNumber


    # -----------------------------------------------------------------------
    # STEP 3 - FIND THE CATALOG FOR THIS COMPUTER MODEL
    # -----------------------------------------------------------------------
    # Join-Path combines a folder path and a file name.
    # This is easier to maintain than manually joining paths with backslashes.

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

    # Extract the catalog file name from the manifest path.
    # Then add the .xml extension expected by this script.
    $CatalogFile = [System.IO.Path]::GetFileNameWithoutExtension(
        $ManifestPath
    ) + '.xml'

    $CatalogPath = Join-Path `
        -Path $DirectoryPath `
        -ChildPath $CatalogFile


    # -----------------------------------------------------------------------
    # STEP 4 - LOAD THE CATALOG LOOKUP TABLE
    # -----------------------------------------------------------------------
    # Load the catalog once. The script can then quickly find the matching
    # update details by Release ID while processing the event history.

    $ComponentLookup = Import-ComponentLookup `
        -XmlPath $CatalogPath


    # -----------------------------------------------------------------------
    # STEP 5 - MAKE SURE THE REGISTRY DESTINATION EXISTS
    # -----------------------------------------------------------------------
    # HKLM is short for HKEY_LOCAL_MACHINE.
    # This registry area is available to all users of the computer.
    #
    # Creating the parent key here ensures the registry destination exists
    # before the script starts writing individual update records.

    if (-not (Test-Path -LiteralPath $RegistryPath -PathType Container)) {
        New-Item -Path $RegistryPath -ItemType Directory -Force |
            Out-Null
    }


    # -----------------------------------------------------------------------
    # STEP 6 - READ DELL UPDATE HISTORY
    # -----------------------------------------------------------------------
    # Get-CimInstance reads UpdateEvents from Dell's WMI/CIM namespace.
    #
    # The @() syntax ensures $Events is always an array, even if Windows
    # returns only one event. This makes the event count check reliable.

    $Events = @(Get-CimInstance `
        -Namespace $Namespace `
        -ClassName 'UpdateEvents' `
        -ErrorAction Stop)

    # If no events are found, display a message and leave the try block.
    # PowerShell still runs the finally block to clean up temporary files.
    if ($Events.Count -eq 0) {
        Write-Host 'No update events found.' -ForegroundColor Yellow
        return
    }


    # -----------------------------------------------------------------------
    # STEP 7 - PROCESS EACH UPDATE EVENT
    # -----------------------------------------------------------------------
    # For every event, the script:
    #   - Reads the values reported by Dell.
    #   - Looks up the Release ID in the catalog.
    #   - Determines whether the update succeeded and needs a reboot.
    #   - Writes the update information to the Windows Registry.
    #   - Creates an object that can be displayed in PowerShell.

    $Results = foreach ($Event in $Events) {

        # Read the values recorded by Dell for this update event.
        $ReleaseId = [string]$Event.SWBReleaseID
        $ReturnCodeValue = [int]$Event.ExecutionReturnCode
        $ComponentTypeValue = [int]$Event.ComponentType
        $EventTypeValue = [int]$Event.EventType

        # Start with no catalog information.
        $Metadata = $null

        # Find the matching catalog entry using the Release ID.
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

        $releaseDate = if ($Metadata) {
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


        # -------------------------------------------------------------------
        # STEP 7A - BUILD THE REGISTRY KEY FOR THIS UPDATE
        # -------------------------------------------------------------------
        # Each update gets its own registry subkey, named using its Release ID.
        #
        # Example:
        # HKLM:\SOFTWARE\DELL\UpdateService\UpdateHistory\F4WNV
        #
        # ConvertTo-SafeRegistryName replaces certain special characters
        # before the ID is used in the registry path.

        $SafeUpdateID = ConvertTo-SafeRegistryName `
            -Value $ReleaseId

        $EventRegistryPath = Join-Path `
            -Path $RegistryPath `
            -ChildPath $SafeUpdateID


        # -------------------------------------------------------------------
        # STEP 7B - PREPARE THE REGISTRY VALUES
        # -------------------------------------------------------------------
        # A hash table stores the names and values that will be written.
        # Write-RegistryProperties creates the key and writes each value.
        #
        # RecordedAt is generated when this registry record is written.

        $RegistryProperties = @{
            ComputerName   = $env:COMPUTERNAME
            UpdateID       = $ReleaseId
            Component      = [string]$ComponentTypes[$ComponentTypeValue]
            EventStatus    = [string]$EventTypes[$EventTypeValue]
            ReturnCode     = [string]$ReturnCodes[$ReturnCodeValue]
            Successful     = [int]$Successful
            RebootRequired = [int]$RebootRequired
            RecordedAt     = (Get-Date).ToString('o')
            Display        = $Display
            VendorVersion  = $VendorVersion
            ReleaseDate    = $releaseDate
        }

        # Create the registry key and write all of its values.
        Write-RegistryProperties `
            -Path $EventRegistryPath `
            -Properties $RegistryProperties


        # -------------------------------------------------------------------
        # STEP 7C - CREATE THE OUTPUT RECORD
        # -------------------------------------------------------------------
        # PSCustomObject creates an object with named properties.
        # PowerShell displays these properties when $Results is output.
        #
        # IMPORTANT:
        # The original script does not include RecordedAt in this object.
        # It is written to the registry above, but is not part of the
        # console output. This version preserves that original behavior.

        [PSCustomObject]@{
            Component      = [string]$ComponentTypes[$ComponentTypeValue]
            ComputerName   = $env:COMPUTERNAME
            Display        = $Display
            EventStatus    = [string]$EventTypes[$EventTypeValue]
            RebootRequired = $RebootRequired
            ReleaseDate    = $releaseDate
            ReturnCode     = [string]$ReturnCodes[$ReturnCodeValue]
            Successful     = $Successful
            UpdateID       = $ReleaseId
            VendorVersion  = $VendorVersion
        }
    }


    # -----------------------------------------------------------------------
    # STEP 8 - DISPLAY THE RESULTS
    # -----------------------------------------------------------------------
    # Output the collected objects to the PowerShell console.
    # These are the same records created in Step 7C.
    $Results
}
catch {
    # If a command in the try block fails, PowerShell runs this section.
    # $_ represents the error that was caught.
    Write-Error `
        -Message "Unable to process Dell update history: $($_.Exception.Message)"
}
finally {

    # -----------------------------------------------------------------------
    # STEP 9 - CLEAN UP TEMPORARY FILES
    # -----------------------------------------------------------------------
    # This section runs whether the script succeeds, fails, or returns early.
    #
    # Remove-Folder deletes the configured working directory and everything
    # inside it. Verify the Destination setting before deploying the script.

    try {
        Remove-Folder -FolderPath $Destination |
            Out-Null
    }
    catch {
        # Report a cleanup problem separately.
        Write-Warning `
            "Cleanup failed for '$Destination': $($_.Exception.Message)"
    }
}


# ===========================================================================
# END OF SCRIPT
# ===========================================================================
# When the script finishes:
#   - Dell update events have been collected, if available.
#   - Registry values have been created or updated.
#   - The results have been displayed in the PowerShell console.
#   - The temporary working directory has been removed.
#
# Remember:
#   Re-running the script for an existing Release ID updates that registry
#   subkey. It does not create a separate registry entry for each occurrence.
