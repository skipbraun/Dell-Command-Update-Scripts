# Install required modules if not already installed
Install-Module Az.Accounts -Scope CurrentUser -Force

# Connect to Azure
Connect-AzAccount

# Select your subscription
Set-AzContext -Subscription "1121212121-3a85-4f6e-8547-10e683d42463"

# Workspace details
$resourceGroupName = "law-dcu"
$workspaceName     = "LogAnalyticsWorkspaces"
$tableName         = "DellDCUWMI_CL"

# Get API version from the Azure resource provider
# Use a stable Log Analytics API version
$apiVersion = "2023-09-01"

# Build deletion filters
$body = @{
    filters = @(
        @{
            column   = "EventStatus_s"
            operator = "=="
            value    = ""
        }
    )
} | ConvertTo-Json -Depth 5

# Build API URL
$subscriptionId = (Get-AzContext).Subscription.Id

$url = "https://management.azure.com/subscriptions/$subscriptionId/resourceGroups/$resourceGroupName/providers/Microsoft.OperationalInsights/workspaces/$workspaceName/tables/$tableName/deleteData?api-version=$apiVersion"

# Submit deletion
$response = Invoke-AzRestMethod `
    -Method POST `
    -Uri $url `
    -Payload $body

Write-Host "Deletion request submitted."
$response
