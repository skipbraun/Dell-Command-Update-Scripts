#Adapted from cmd files posted by Phil Halcomb
#Powershell written and optimized by Harry Zwez
#Dubugging by JD Duncan
#Modified to run in a TS by Skip Braun

write-host "Dell Command Update Conifguration Script"
write-host "Disabling first run pop-up"


$registryPath = "HKLM:\SOFTWARE\Dell\UpdateService\Clients\CommandUpdate\Preferences\CFG"
$Name = "ShowSetupPopup"
$Value = "0"

Set-ItemProperty -Type DWord -Path $registryPath -Name $Name -Value $Value 

if ($? -eq $FALSE)
{
write-host "Failed to Disable first run pop-up..."
Exit 1
}
else
{ 
write-host "First run pop-up disabled..."
}

write-host "Setting configuration parameters in Dell Command Update"

$Name = "DCUconfigured"
$Value = "1"

Set-ItemProperty -Type Dword -Path $registryPath -Name $Name -Value $Value 

if ($? -eq $False)
{
write-host "Failed to set Dell Command Update configuration parameters..."
Exit 1
}
Else
{
Write-host "Dell Command Update configuration parameters set..."
}

#Starting configuration Process of Client

$Folder = 'C:\Program Files\Dell\CommandUpdate'
$enginepath

if(Test-Path -Path $Folder)
{
Write-host "Path Exists!"
Write-host "Universal DCU"
$enginepath = 'C:\Program Files\Dell\CommandUpdate\dcu-cli.exe'
}
else
{
Write-host "Path doesn't exist..."
Write-Host "NON Universal DCU"
$enginepath = 'C:\Program Files (x86)\Dell\CommandUpdate\dcu-cli.exe'
}

If(!$enginepath)
{
Write-Host "DCU Path not found!!!"
Exit 1
} 
Else
{
Write-Host "Variable set continute configuration"
Start-Process -FilePath $enginepath -ArgumentList "/applyUpdates -silent -autoSuspendBitLocker=enable" -NoNewWindow -wait
Exit 0 
}



