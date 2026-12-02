@echo off
REM ************************************************************************************************************************************************** 
REM Sample Dell Command Update script.  
REM Not intended for production use, used as an example to show the basics of writing a script for your environment. 
REM Written by Skip Braun 8/8/2022
REM https://dl.dell.com/content/manual17524146-dell-command-update-version-5-x-reference-guide.pdf?language=en-us
REM **************************************************************************************************************************************************

REM **************************************************************************************************************************************************
REM Check to ensure DCU is installed and verify correct directory and sets the variable "location" to the correct install path for use later in the batch file
REM **************************************************************************************************************************************************
if exist "C:\Program Files (x86)\Dell\CommandUpdate\dcu-cli.exe" (set location="C:\Program Files (x86)\Dell\CommandUpdate")
if exist "C:\Program Files\Dell\CommandUpdate\dcu-cli.exe" (set location="C:\Program Files\Dell\CommandUpdate")



REM **************************************************************************************************************************************************
REM Prevent initial popup from displaying if it is a new install of DCU
REM **************************************************************************************************************************************************
reg add HKLM\SOFTWARE\Dell\UpdateService\Clients\CommandUpdate\Preferences\CFG /v ShowSetupPopup /t REG_DWORD /d 0x00000000 /f 


REM **************************************************************************************************************************************************
REM This section configures the options that the DCU client will use when it either scans for updates or applies updates
REM This line sets the BIOS password in the application defaults, if putting the password in clear text is an issue, you can generate an 
REM Encrypted Password to use with the /applyupdates command using the /generateEncryptedPassword command
REM **************************************************************************************************************************************************
%location%\dcu-cli /configure -biosPassword="password"


REM **************************************************************************************************************************************************
REM This line suspends bit locker during a BIOS update (required to update the BIOS)
REM **************************************************************************************************************************************************
%location%\dcu-cli /configure -autoSuspendBitLocker=enable


REM **************************************************************************************************************************************************
REM This turns off automatic scheduling and sets DCU to manual mode so it only runs when you send it a command to applyupdates
REM **************************************************************************************************************************************************
%location%\dcu-cli.exe /configure -scheduleManual


REM **************************************************************************************************************************************************
REM  Install deferral, (if enabled) allows the end user to defer the updates
REM  deferralInstallInterval is set in hours, acceptable values are 1-99
REM  deferralInstallCount is how many times they are allowed to defer, acceptable values are 1-9
REM **************************************************************************************************************************************************
REM %location%\dcu-cli.exe /configure -installationDeferral=enable
reg add HKLM\SOFTWARE\Dell\UpdateService\Clients\CommandUpdate\Preferences\Settings\Schedule /v InstallationDeferral /t REG_DWORD /d 0x00000001 /f 
%location%\dcu-cli.exe /configure -deferralInstallInterval=8
%location%\dcu-cli.exe /configure -deferralInstallCount=2


REM **************************************************************************************************************************************************
REM  Reboot deferral, (if enabled) allows the end user to defer the restart after the updates
REM  deferralRestartInterval is set in hours, acceptable values are 1-99
REM  deferralRestartCount is how many times they are allowed to defer, acceptable values are 1-9
REM **************************************************************************************************************************************************
REM %location%\dcu-cli /configure -systemRestartDeferral=enable
reg add HKLM\SOFTWARE\Dell\UpdateService\Clients\CommandUpdate\Preferences\Settings\Schedule /v SystemRestartDeferral /t REG_DWORD /d 0x00000001 /f 
%location%\dcu-cli.exe /configure -deferralRestartInterval=8
%location%\dcu-cli.exe /configure -deferralRestartCount=2


REM **************************************************************************************************************************************************
REM Allows the user to enable or disable toast notifications. If disabled, the user will only see the mandatory reboot notification and will not be able
REM Deffer installs
REM **************************************************************************************************************************************************
%location%\dcu-cli /configure -updatesNotification=Enable


REM **************************************************************************************************************************************************
REM  -heading -Allows the user to set the heading for the notification.
REM  Expected value(s): text for heading of the notification.The maximum length of the heading is 80 characters.
REM  -body -Allows the user to set the content/body for the notification.
REM  Expected value(s): text for content of the notification.The maximum length of the body is 750 characters.
REM  -timestamp -Allows the user to set the timestamp for the notification.
REM  Expected value(s): future date and time to schedule the notification.
REM **************************************************************************************************************************************************
%location%\dcu-cli.exe /customnotification -heading="CompanyName" -body="Your CompanyName has set an update policy for this computer and Updates are required" 


REM **************************************************************************************************************************************************
REM Look for updates by service tag or by model, by model casts a larger net
REM Options ShowAllForPlatform, ShowOnlyForSystemConfig 
REM **************************************************************************************************************************************************

reg add HKLM\SOFTWARE\Dell\UpdateService\Clients\CommandUpdate\Preferences\Settings\UpdateFilter /v FilterApplicableMode /t REG_SZ /d "ShowOnlyForSystemConfig" /f 


REM **************************************************************************************************************************************************
REM This line sets the Options for Update type, available values are -updatetype=bios,firmware,driver,application,Utility,others
REM **************************************************************************************************************************************************
%location%\dcu-cli.exe /configure -updatetype=bios,firmware,driver,application,Utility,others

REM **************************************************************************************************************************************************
REM This line sets the Options for Device Category, available values are -updateDeviceCategory=audio,video,network,storage,input,chipset,others
REM best practice for Rugged -updateDeviceCategory=audio,video,storage,input,chipset (will not try to update the GPS/Mobile card)
REM **************************************************************************************************************************************************
%location%\dcu-cli.exe /configure -updateDeviceCategory=audio,video,network,storage,input,chipset,others


REM **************************************************************************************************************************************************
REM This line sets the Options for Severity, available values are -updateSeverity=security,critical,recommended,optional
REM **************************************************************************************************************************************************
%location%\dcu-cli.exe /configure -updateSeverity=security,critical,recommended,optional


REM **************************************************************************************************************************************************
REM This line prevents the end user from making changes via the user interface. Starting with version 4.6, non admin users are locked out of settings by default.
REM **************************************************************************************************************************************************
REM %location%\dcu-cli.exe /configure -locksettings=enable


REM **************************************************************************************************************************************************
REM This line uses the settings you set above to scan for updates. It will list the out put to the file in the command
REM **************************************************************************************************************************************************
echo on
%location%\dcu-cli.exe /scan -outputLog=C:\temp\%computername%.log
echo off

REM **************************************************************************************************************************************************
REM This line applies the updates and logs the output to a file
REM **************************************************************************************************************************************************
REM %location%\dcu-cli.exe /applyUpdates -outputLog=C:\temp\%computername%.log -silent
REM %location%\dcu-cli /applyupdates -encryptedPassword="AcULCABWt6T8PPF0+G9g+iaXi4cUH+Sa3l2WxPzxARqfRS0R2j/QDsSfRpRGjlVv9axwO9viE7oo9AS4BA==" -encryptionKey="Key123" -outputLog=C:\temp\%computername%.log -silent



