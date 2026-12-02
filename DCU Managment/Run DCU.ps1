 

Clear-Host


# Find the installation location of Dell Command Update.  If not found EXIT script. 
$SearchPath = (get-ItemProperty HKLM:\SOFTWARE\DELL\UpdateService\Clients\CommandUpdate\Preferences\Settings).InstallPath
# If DCU is found the $searchpath comes with a trailing backslash so we need to remove it.
$SearchPath = $SearchPath.Substring(0,$SearchPath.Length-1)
# Set the path to dcu-cli.exe
$DCUEXEPath = "$SearchPath\dcu-cli.exe"




# #####################################################################################################################################################

# SHOWN BELOW IS JUST AN EXAMPLE OF WHAT CUSTOMERS CAN DO.  THEY WOULD NEED TO READ THE DCU DOC'S TO FIND THEIR EXACT SETTINGS FOR THEIR ENVIRONMENTS #

# #####################################################################################################################################################


 
Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -biosPassword='password'" 

Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -autoSuspendBitLocker=enable" 
  
Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -updateType=bios,firmware,driver,application,Utility,others"

Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -updateDeviceCategory=audio,video,network,storage,input,chipset,others"

Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -updateSeverity=security,critical,recommended,optional"

Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -scheduleAuto"

Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -scheduleAction=DownloadInstallAndNotify"

Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -userConsent=disable"

Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -scheduleAction=DownloadInstallAndNotify"

Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -systemRestartDeferral=enable -deferralRestartInterval=8 -deferralRestartCount=2"

Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -installationDeferral=enable  -deferralInstallInterval=8 -deferralInstallCount=2"

Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList  "/customnotification -heading='CompanyName' -body='Your CompanyName has set an update policy for this computer and Updates are required'" 

#Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure /configure -updatesNotification=disable"  # can be set to enable as well

#Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -scheduledReboot=30"

#Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -lockSettings=disable"  #can be set to "enable" if needed

#Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -reboot=disable"



# #####################################################################################################################################################


#Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/scan -silent -outputLog=C:\temp\%computername%.log"

#Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/configure -exportSettings=C:\ProgramData\Dell\CommandUpdate"

#Start-Process -Wait -WindowStyle Hidden -FilePath $DCUEXEPath -ArgumentList "/applyUpdates -silent -outputlog=C:\temp\%computername%_DCU.log"

Exit 0

