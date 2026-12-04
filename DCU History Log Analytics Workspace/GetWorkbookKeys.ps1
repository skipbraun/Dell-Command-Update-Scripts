
# This script connects to your Log Analytics Workspace and returns your
# Workspace Shared Key, which is required to establish a connection.

# To get your Workspace ID, open Log Analytics and navigate to your workspace.
# Click Overview and retrieve the following information:
#   - Workspace ID
#   - Resource Group
#   - Workspace Name

# Replace -ResourceGroupName with your Resource Group,
# and set the name to your Log Analytics Workspace name.

# Examples of the required data points:
# $WorkspaceId  = "91121212c0-eaff-5bd7-919e-dc4f410b2c5a"
# $ResourceGroup = "LAW-DCU"
# $LAWName       = "LogAnalyticsWorkspaces"
# $SharedKey     = "SecondarySharedKey" returned by this script.
# The Shared Key will typically be approximately 85-95 characters long.

# This section installs the required PowerShell modules if they are not
# already installed.


Install-Module -Name Az.OperationalInsights -Repository PSGallery -Force -Scope CurrentUser 

# This Connects to Azure
Connect-AzAccount

Get-AzOperationalInsightsWorkspaceSharedKey -ResourceGroupName "LAW-DCU" -Name "LogAnalyticsWorkspaces"

# This scriot retunrs
#PrimarySharedKey   : Ignore this one
#SecondarySharedKey : Use this one

 
