
# Dell Script Deployment
$SourcePath      = $PSScriptRoot
$DestinationPath = "C:\ProgramData\Dell\Scripts"

$Files = @(
    "DCUResultsReg.ps1"
    "SetScheduledTask.ps1"
)

try {
    # Create destination directory if it doesn't exist
    if (-not (Test-Path -Path $DestinationPath)) {
        New-Item -Path $DestinationPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
    }

    # Copy files from Intune deployment source
    foreach ($File in $Files) {
        $SourceFile = Join-Path -Path $SourcePath -ChildPath $File
        $DestinationFile = Join-Path -Path $DestinationPath -ChildPath $File

        if (-not (Test-Path -Path $SourceFile -PathType Leaf)) {
            throw "Source file not found: $SourceFile"
        }

        Copy-Item -Path $SourceFile -Destination $DestinationFile -Force -ErrorAction Stop

        if (-not (Test-Path -Path $DestinationFile -PathType Leaf)) {
            throw "File copy failed: $DestinationFile"
        }
    }

    # Execute SetScheduledTask.ps1
    $ScriptPath = Join-Path -Path $DestinationPath -ChildPath "SetScheduledTask.ps1"

    Write-Output "Executing $ScriptPath"

    & $ScriptPath

    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
        throw "SetScheduledTask.ps1 returned exit code $LASTEXITCODE"
    }

    Write-Output "Dell scripts deployed successfully."

    exit 0
}
catch {
    Write-Error "Dell script deployment failed: $($_.Exception.Message)"
    exit 1
}
