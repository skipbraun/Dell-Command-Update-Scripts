REM ************************************************************************************************************************************************** 
REM Sample Dell Command Update script.  
REM Not intended for production use, used as an example to show the basics of writing a script for your environment. 
REM Written by Skip Braun 8/8/2022
REM https://dl.dell.com/content/manual13608255-dell-command-update-version-4-x-reference-guide.pdf?language=en-us&ps=true
REM **************************************************************************************************************************************************

REM **************************************************************************************************************************************************
REM Check to ensure DCU is installed and verify correct directory and sets the variable "location" to the correct install path for use later in the batch file
REM **************************************************************************************************************************************************

if exist "C:\Program Files (x86)\Dell\CommandUpdate\dcu-cli.exe" (set location="C:\Program Files (x86)\Dell\CommandUpdate")
if exist "C:\Program Files\Dell\CommandUpdate\dcu-cli.exe" (set location="C:\Program Files\Dell\CommandUpdate")

REM **************************************************************************************************************************************************
REM Disables lock settings and restores all settings to default
REM **************************************************************************************************************************************************
%location%\dcu-cli.exe /configure -locksettings=disable
%location%\dcu-cli.exe /configure -restoredefaults




