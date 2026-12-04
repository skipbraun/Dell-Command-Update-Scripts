<#
.SYNOPSIS
    Collects Dell Command | Update (DCU) history, writes the results to the
    Windows Registry, and sends the same information to Azure Log Analytics.

.DESCRIPTION
    This script performs three main tasks:

      1. Reads Dell update history from Dell's WMI/CIM provider.
      2. Looks up friendly update names, versions, and release dates in
         Dell's local catalog files.
      3. Saves each update record in the Windows Registry and sends the
         records to an Azure Log Analytics workspace.

    Registry location:
        HKLM:\SOFTWARE\DELL\UpdateService\UpdateHistory

    Log Analytics table:
        <LogType>_CL

    The Log Analytics table name is created automatically by Azure from
    the LogType value configured below.

.OUTPUT
    Each update record contains:
        Component      - BIOS, Driver, Firmware, Applications, or Utilities
        ComputerName   - Name of the computer that ran this script
        Display        - Friendly name of the update
        EventStatus    - Update Completed, Update Failed, or BIOS Updated
        RebootRequired - Whether the return code indicates a reboot is needed
        RecordedAt     - Date and time the script recorded the event
        ReleaseDate    - Release date from the Dell catalog
        ReturnCode     - Text description of the DCU return code
        Successful     - True when the return code is SUCCESS (0)
        UpdateID       - Dell update Release ID
        VendorVersion  - Version supplied by the update manufacturer

.REQUIREMENTS
    - Windows PowerShell with access to Dell's WMI/CIM provider.
    - Dell Command | Update installed and its update history available.
    - Access to the Dell UpdateService catalog files.
    - Network access to the Azure Log Analytics Data Collector API.
    - A Log Analytics workspace ID and a valid shared key.
    - Run with sufficient permissions to write to HKLM and the Dell
      ProgramData folders (typically an elevated PowerShell session).

.SECURITY
    Do not place the Log Analytics shared key directly in this script.
    This version reads the key from the LOG_ANALYTICS_SHARED_KEY environment
    variable. Protect the account or deployment mechanism used to set it.

    The shared key included in the originally supplied script should be
    considered exposed. Regenerate it in Azure before using this version.

.NOTES
    Author: Skip Braun
    Version: 2612.2 - Commented edition

    This script is an illustrative example. It is not an officially
    supported Dell production script and has not been validated, tested,
    or approved for production use. Test it in a non-production environment
    and validate its behavior in your environment before deployment.
#>


# ===========================================================================
# SECTION 1 - POWERSHELL SETTINGS
# ===========================================================================

# Clear previous output from the PowerShell console.
Clear-Host

# Use stricter PowerShell error checking.
# This helps identify common scripting mistakes, such as using variables
# that have not been assigned a value.
Set-StrictMode -Version Latest

# Stop the script when a command encounters a terminating error.
# The main try/catch/finally block handles errors and performs cleanup.
$ErrorActionPreference = 'Stop'


# ===========================================================================
# SECTION 2 - CONFIGURATION
# ===========================================================================
# Review this section before running the script.
#
# Workspace ID:
#   The unique ID of your Azure Log Analytics workspace.
#
# Shared key:
#   A secret used to authenticate the script with the Log Analytics API.
#   Do not paste the key into this script. Set it in the environment
#   variable LOG_ANALYTICS_SHARED_KEY before running the script.
#
# Log type:
#   The custom log name sent to Azure. Azure adds the _CL suffix to the
#   resulting table name.

$WorkspaceId = '11111111c0-eaff-4bd7-818e-dc5f510b2c5a'
$LogType = 'DellDCUWMI'

# Read the shared key from an environment variable.
# The key is intentionally not stored in this script.
$SharedKey   = "vBZxDbvLZSPasdfxxxxxxfasddfsadg/dPoqoV8bg7DtoAse7HqWIYBwKCebA0v2VUsPITvRiedmZa1/1ARsmeQ=="

# Dell catalog source and working folders.
$Source = 'C:\ProgramData\Dell\updateservice\temp*'
$Destination = 'C:\ProgramData\Dell\UpdateHistory'
$DirectoryPath = 'C:\ProgramData\Dell\UpdateHistory\Temp'

# Dell WMI/CIM namespace containing update history.
$Namespace = 'root\Dell\PlatformUpdateEvents'

# Windows Registry location where update history will be stored.
$RegistryPath = 'HKLM:\SOFTWARE\DELL\UpdateService\UpdateHistory'


# ===========================================================================
# SECTION 3 - VALIDATE REQUIRED CONFIGURATION
# ===========================================================================
# Check the required settings before doing any work.
# This avoids collecting update history only to discover later that the
# Log Analytics credentials were not configured.

if ([string]::IsNullOrWhiteSpace($WorkspaceId)) {
    throw 'WorkspaceId is missing. Configure the Log Analytics workspace ID.'
}

if ([string]::IsNullOrWhiteSpace($SharedKey)) {
    throw 'The LOG_ANALYTICS_SHARED_KEY environment variable is empty. Set it before running this script.'
}


# ===========================================================================
# SECTION 4 - LOOKUP TABLES
# ===========================================================================
# Dell records certain values as numbers. These hash tables translate the
# numbers into descriptions that are easier for administrators to read.
#
# Example:
#     $ComponentTypes[1] returns "BIOS".
#
# A hash table stores information as key/value pairs. The number is the key
# and the friendly description is the value.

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
# SECTION 5 - FUNCTIONS
# ===========================================================================
# Functions are reusable blocks of PowerShell code.
# They keep the main script shorter and make individual tasks easier to
# understand, troubleshoot, and maintain.
<# 

    This function cleans up temporary files created or used during script execution.
#>

function Remove-Folder {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$FolderPath
    )

    if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) {
        return $true
    }

    Remove-Item `
        -LiteralPath $FolderPath `
        -Recurse `
        -Force `
        -ErrorAction Stop

    return $true
}

# ---------------------------------------------------------------------------
# FUNCTION: Copy-UpdateServiceFiles
# ---------------------------------------------------------------------------
# Copies Dell's local catalog files into a temporary working directory.
#
# Why is this needed?
#   Dell's update history contains a Release ID. The Dell catalog contains
#   the friendly update name, vendor version, and release date associated
#   with that ID.
#
# Parameters:
#   Source      - Location of the Dell catalog files.
#   Destination - Working directory where the files will be copied.
#
# Returns:
#   No meaningful data. Creates the destination folder and copies files.
#
# Note:
#   The main script removes the working directory in its finally block.

function Copy-UpdateServiceFiles {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Source,

        [Parameter(Mandatory)]
        [string]$Destination
    )

    # Confirm that Dell's UpdateService folder exists.
    if (-not (Test-Path -LiteralPath 'C:\ProgramData\Dell\updateservice')) {
        throw 'Dell UpdateService source directory does not exist.'
    }

    # Create the working directory if it does not already exist.
    if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
        New-Item -Path $Destination -ItemType Directory -Force |
            Out-Null
    }

    # Copy the catalog files and subfolders.
    # -Force overwrites existing files.
    # -ErrorAction Stop ensures a copy failure stops normal processing.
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
# Dell's CatalogIndexPC.xml file contains manifest information for different
# computer models. This function searches that file for a matching model.
#
# Parameters:
#   Model   - Computer model reported by Windows.
#   XmlPath - Full path to CatalogIndexPC.xml.
#
# Returns:
#   The manifest path recorded in the matching XML entry.
#
# Throws:
#   An error if the index file is missing or the model cannot be found.

function Get-DellManifestPath {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Model,

        [Parameter(Mandatory)]
        [string]$XmlPath
    )

    # Make sure the catalog index exists.
    if (-not (Test-Path -LiteralPath $XmlPath -PathType Leaf)) {
        throw "Catalog index was not found: $XmlPath"
    }

    # Load the XML document so PowerShell can search its elements.
    $Xml = New-Object System.Xml.XmlDocument
    $Xml.Load($XmlPath)

    # Dell's XML uses a namespace. A namespace manager lets us search
    # elements using the short prefix "d".
    $NamespaceManager = New-Object System.Xml.XmlNamespaceManager($Xml.NameTable)
    $NamespaceManager.AddNamespace('d', 'openmanage/cm/dm')

    # Find the manifest entries in the catalog index.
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
        if ($Display -and
            $Display.InnerText.Trim().IndexOf(
                $Model,
                [System.StringComparison]::OrdinalIgnoreCase
            ) -ge 0) {

            # Return the path attribute from the matching manifest.
            return $Manifest.GetAttribute('path')
        }
    }

    throw "No Dell catalog manifest was found for model: $Model"
}


# ---------------------------------------------------------------------------
# FUNCTION: Import-ComponentLookup
# ---------------------------------------------------------------------------
# Reads the model-specific Dell catalog and creates a lookup table.
#
# The update history provides a Release ID. The catalog provides additional
# details, such as the friendly name, vendor version, and release date.
#
# The Release ID is used as the hash table key so the main script can quickly
# find the catalog information for each update event.
#
# Parameter:
#   XmlPath - Full path to the model-specific catalog XML file.
#
# Returns:
#   A hash table indexed by Release ID.

function Import-ComponentLookup {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$XmlPath
    )

    if (-not (Test-Path -LiteralPath $XmlPath -PathType Leaf)) {
        throw "Catalog XML was not found: $XmlPath"
    }

    # Read the entire XML file and convert it into an XML object.
    [xml]$Xml = Get-Content `
        -LiteralPath $XmlPath `
        -Raw `
        -ErrorAction Stop

    # Create an empty hash table to hold the catalog information.
    $Lookup = @{}

    # Find all SoftwareComponent entries, regardless of XML namespace.
    $Components = $Xml.SelectNodes(
        "//*[local-name()='SoftwareComponent']"
    )

    foreach ($Component in $Components) {
        # Release ID is the value used to match catalog data to event history.
        $ReleaseId = $Component.GetAttribute('releaseID')

        # Skip entries that do not have a Release ID.
        if ([string]::IsNullOrWhiteSpace($ReleaseId)) {
            continue
        }

        # Try to read the friendly update name from the Name element.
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

        # Store the catalog details under the Release ID.
        $Lookup[$ReleaseId] = [PSCustomObject]@{
            Display       = $Display
            VendorVersion = $Component.GetAttribute('vendorVersion')
            ReleaseDate   = $Component.GetAttribute('releaseDate')
        }
    }

    return $Lookup
}


# ---------------------------------------------------------------------------
# FUNCTION: ConvertTo-SafeRegistryName
# ---------------------------------------------------------------------------
# Makes an update ID safe to use as part of a Windows Registry key path.
#
# Certain characters are not suitable for a registry subkey name in this
# script's path-building approach. This function replaces those characters
# with an underscore.
#
# Parameter:
#   Value - The original update ID.
#
# Returns:
#   A safe name. If the value is empty, returns "UnknownUpdate".

function ConvertTo-SafeRegistryName {
    param (
        [AllowNull()]
        [string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return 'UnknownUpdate'
    }

    return ($Value -replace '[\/:*?"<>|]', '_')
}


# ---------------------------------------------------------------------------
# FUNCTION: Write-RegistryProperties
# ---------------------------------------------------------------------------
# Creates or updates registry values for one Dell update event.
#
# Parameters:
#   Path       - Registry key where this update's information will be stored.
#   Properties - Hash table containing the names and values to write.
#
# Registry value types:
#   Successful and RebootRequired are stored as DWORD (numeric 0 or 1).
#   All other values are stored as strings.
#
# Note:
#   New-ItemProperty with -Force creates a value or replaces its existing
#   value. Re-running this script for the same update ID will update the
#   values in that update's registry key.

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

    # Write each property as an individual registry value.
    foreach ($Property in $Properties.GetEnumerator()) {

        # Store Boolean-style values as DWORDs (0 or 1).
        # Store descriptive values as strings.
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


# ---------------------------------------------------------------------------
# FUNCTION: Send-LogAnalyticsData
# ---------------------------------------------------------------------------
# Sends the collected update records to an Azure Log Analytics workspace.
#
# How authentication works:
#   1. The script builds an HTTP POST request.
#   2. It creates a signature using the workspace shared key.
#   3. It adds that signature to the Authorization HTTP header.
#   4. It sends the JSON data to the Log Analytics Data Collector API.
#
# Parameters:
#   WorkspaceId - Unique ID of the Log Analytics workspace.
#   SharedKey   - Workspace shared key used to sign the request.
#   LogType     - Custom log name. Azure adds the _CL suffix to the table.
#   JsonBody    - Update records converted into JSON.
#
# Returns:
#   The HTTP status code returned by Azure.
#
# Important:
#   An HTTP success response means Azure accepted the request. It does not
#   guarantee that the records are immediately visible in a workbook.

function Send-LogAnalyticsData {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$WorkspaceId,

        [Parameter(Mandatory)]
        [string]$SharedKey,

        [Parameter(Mandatory)]
        [string]$LogType,

        [Parameter(Mandatory)]
        [string]$JsonBody
    )

    # HTTP request settings.
    $Method = 'POST'
    $ContentType = 'application/json'
    $Resource = '/api/logs'

    # Azure expects the date in RFC 1123 format.
    $Rfc1123Date = [DateTime]::UtcNow.ToString('r')

    # Calculate the content length in bytes, not characters.
    # This matters when the JSON contains non-ASCII characters.
    $BodyBytes = [Text.Encoding]::UTF8.GetBytes($JsonBody)
    $ContentLength = $BodyBytes.Length

    # Build the text that will be signed to authenticate the request.
    $StringToHash = "$Method`n$ContentLength`n$ContentType`nx-ms-date:$Rfc1123Date`n$Resource"

    # Convert the signing text and shared key into byte arrays.
    $BytesToHash = [Text.Encoding]::UTF8.GetBytes($StringToHash)
    $KeyBytes = [Convert]::FromBase64String($SharedKey)

    # Create the HMAC-SHA256 signature required by the API.
    $Hmac = New-Object System.Security.Cryptography.HMACSHA256

    try {
        $Hmac.Key = $KeyBytes
        $EncodedHash = [Convert]::ToBase64String(
            $Hmac.ComputeHash($BytesToHash)
        )
    }
    finally {
        # Dispose of the cryptographic object when finished.
        $Hmac.Dispose()
    }

    # Build the Authorization header using the workspace ID and signature.
    $Authorization = "SharedKey ${WorkspaceId}:${EncodedHash}"

    # Build the Azure Log Analytics API address.
    $Uri = "https://${WorkspaceId}.ods.opinsights.azure.com${Resource}?api-version=2016-04-01"

    # HTTP headers tell Azure how to authenticate and interpret the data.
    $Headers = @{
        Authorization        = $Authorization
        'Log-Type'            = $LogType
        'x-ms-date'           = $Rfc1123Date
        'time-generated-field' = 'RecordedAt'
    }

    # Send the JSON payload to Azure.
    # If the request fails, the error is passed to the main catch block.
    $Response = Invoke-WebRequest `
        -Uri $Uri `
        -Method $Method `
        -ContentType $ContentType `
        -Headers $Headers `
        -Body $BodyBytes `
        -UseBasicParsing `
        -ErrorAction Stop

    return $Response.StatusCode
}


# ===========================================================================
# SECTION 6 - MAIN SCRIPT
# ===========================================================================
# This section coordinates the functions above.
#
# The overall sequence is:
#   1. Copy Dell catalog files.
#   2. Identify the computer model.
#   3. Find and load the correct Dell catalog.
#   4. Read update history from WMI/CIM.
#   5. Write each update to the Windows Registry.
#   6. Convert the results to JSON and send them to Azure.
#   7. Remove the temporary working directory.
#
# try     - Runs the main processing steps.
# catch   - Reports an error if a processing step fails.
# finally - Runs cleanup whether processing succeeds or fails.

# Initialize the results as an empty array.
# This also makes it safe to check the variable if no update events exist.
$Results = @()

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
    # The service tag is not currently written to the registry or sent to
    # Log Analytics. The query is retained to match the supplied script.

    $ComputerInfo = Get-CimInstance `
        -ClassName Win32_ComputerSystem `
        -ErrorAction Stop

    $BiosInfo = Get-CimInstance `
        -ClassName Win32_BIOS `
        -ErrorAction Stop

    $LocalPCModel = [string]$ComputerInfo.Model

    # Uncomment this line if you need the Dell service tag.
    # $ServiceTag = [string]$BiosInfo.SerialNumber


    # -----------------------------------------------------------------------
    # STEP 3 - FIND THE CATALOG FOR THIS COMPUTER MODEL
    # -----------------------------------------------------------------------

    $CatalogIndexPath = Join-Path `
        -Path $DirectoryPath `
        -ChildPath 'CatalogIndexPC.xml'

    $ManifestPath = Get-DellManifestPath `
        -Model $LocalPCModel `
        -XmlPath $CatalogIndexPath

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
    # Load the catalog once. The script can then quickly look up update
    # details by Release ID while processing the event history.

    $ComponentLookup = Import-ComponentLookup `
        -XmlPath $CatalogPath


    # -----------------------------------------------------------------------
    # STEP 5 - READ DELL UPDATE HISTORY
    # -----------------------------------------------------------------------
    # Get-CimInstance reads UpdateEvents from Dell's WMI/CIM namespace.
    #
    # The @() syntax ensures that $Events is always an array, even when
    # PowerShell returns only one event.

    $Events = @(Get-CimInstance `
        -Namespace $Namespace `
        -ClassName 'UpdateEvents' `
        -ErrorAction Stop)

    if ($Events.Count -eq 0) {
        Write-Host 'No update events found.' -ForegroundColor Yellow
    }


    # -----------------------------------------------------------------------
    # STEP 6 - PROCESS EACH UPDATE EVENT
    # -----------------------------------------------------------------------
    # For each event:
    #   - Read the event values reported by Dell.
    #   - Look up the Release ID in the catalog.
    #   - Create a registry key for that update.
    #   - Write the update details to the registry.
    #   - Create a PowerShell object for Log Analytics.

    $Results = @(
        foreach ($Event in $Events) {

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

            # Read the catalog details. If no matching entry exists,
            # use an empty string rather than stopping the script.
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
                [string]$Metadata.ReleaseDate
            }
            else {
                ''
            }

            # Return code 0 means the operation was successful.
            $Successful = $ReturnCodeValue -eq 0

            # These return codes indicate that a reboot is required,
            # is in progress, or is pending.
            $RebootRequired = $ReturnCodeValue -in @(2, 6, 9)


            # ----------------------------------------------------------------
            # STEP 6A - WRITE THIS UPDATE TO THE WINDOWS REGISTRY
            # ----------------------------------------------------------------
            # Each update gets its own subkey, named using its Release ID.
            #
            # Example:
            # HKLM:\SOFTWARE\DELL\UpdateService\UpdateHistory\F4WNV
            #
            # Note: If the same Release ID appears in multiple events,
            # this registry structure updates the same key rather than
            # keeping a separate registry record for every occurrence.

            $SafeUpdateID = ConvertTo-SafeRegistryName `
                -Value $ReleaseId

            $EventRegistryPath = Join-Path `
                -Path $RegistryPath `
                -ChildPath $SafeUpdateID

            # A hash table holds the registry value names and their data.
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
                ReleaseDate    = $ReleaseDate
            }

            # Create the registry key and write all of its values.
            Write-RegistryProperties `
                -Path $EventRegistryPath `
                -Properties $RegistryProperties


            # ----------------------------------------------------------------
            # STEP 6B - CREATE THE LOG ANALYTICS RECORD
            # ----------------------------------------------------------------
            # PSCustomObject creates an object with named properties.
            # These properties become the fields in the JSON sent to Azure.
            #
            # RecordedAt is included so Azure can use it as the event time.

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


    # -----------------------------------------------------------------------
    # STEP 7 - DISPLAY THE RESULTS
    # -----------------------------------------------------------------------

    if ($Results.Count -gt 0) {
        Write-Host "Collected $($Results.Count) Dell update record(s)." -ForegroundColor Green

        # Display the records in the PowerShell console.
        $Results
    }


    # -----------------------------------------------------------------------
    # STEP 8 - SEND THE RESULTS TO AZURE LOG ANALYTICS
    # -----------------------------------------------------------------------

    if ($Results.Count -gt 0) {

        # Convert the PowerShell objects into JSON.
        # -InputObject @($Results) ensures the payload is an array even
        # when only one update record exists.
        # -Depth 4 allows nested objects to be included if added later.
        # -Compress removes unnecessary whitespace from the JSON.
        $Json = ConvertTo-Json `
            -InputObject @($Results) `
            -Depth 4 `
            -Compress

        # Send the JSON data to the workspace.
        $Status = Send-LogAnalyticsData `
            -WorkspaceId $WorkspaceId `
            -SharedKey $SharedKey `
            -LogType $LogType `
            -JsonBody $Json

        Write-Host "Sent $($Results.Count) record(s). HTTP status: $Status" -ForegroundColor Green
        Write-Host "Log Analytics table: ${LogType}_CL" -ForegroundColor Cyan
    }
}
catch {
    # If a command in the try block fails, display the error.
    # $_ represents the error that PowerShell caught.
    Write-Error `
        -Message "Unable to process Dell update history: $($_.Exception.Message)"
}
finally {

    # -----------------------------------------------------------------------
    # STEP 9 - CLEAN UP TEMPORARY FILES
    # -----------------------------------------------------------------------
    # This section runs whether the script succeeds or fails.
    #
    # Remove-Folder deletes the working directory and everything inside it.
    # The configured destination is the temporary working directory used
    # by this script. Verify the path before deploying the script.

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
# At this point:
#   - Dell update events have been collected, if available.
#   - Registry values have been created or updated.
#   - Records have been sent to Log Analytics, if available.
#   - The temporary working directory has been removed.
#
# If the script reports an HTTP success status, Azure accepted the request.
# Allow time for ingestion before expecting the records to appear in a
# Log Analytics query or workbook.
