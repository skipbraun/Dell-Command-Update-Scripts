# Define the application name
$appName = "Dell Command | Update"

# Find the application by name
$app = Get-WmiObject -Class Win32_Product | Where-Object { $_.Name -like "*$appName*" }

# Check if the application is found
if ($app) {
    Write-Output "Found $appName. Attempting to uninstall..."
    $app | ForEach-Object { $_.InvokeMethod("Uninstall", $null) }
    Write-Output "$appName has been uninstalled successfully."
} else {
    Write-Output "$appName is not installed on this machine."
}
