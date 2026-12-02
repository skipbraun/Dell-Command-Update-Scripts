REM ************************************************************************************************************************************************** 
REM Sample Dell Command Update script.  
REM Not intended for production use, used as an example to show the basics of writing a script for your environment. 
REM Written by Skip Braun 9/1/2022
REM https://dl.dell.com/content/manual13608255-dell-command-update-version-4-x-reference-guide.pdf?language=en-us&ps=true
REM **************************************************************************************************************************************************

REM **************************************************************************************************************************************************
REM Check to ensure DCU is installed and verify correct directory and sets the variable "location" to the correct install path for use later in the batch file
REM **************************************************************************************************************************************************

if exist "C:\Program Files (x86)\Dell\CommandUpdate\dcu-cli.exe" (set location="C:\Program Files (x86)\Dell\CommandUpdate")
if exist "C:\Program Files\Dell\CommandUpdate\dcu-cli.exe" (set location="C:\Program Files\Dell\CommandUpdate")

REM **************************************************************************************************************************************************
REM This option creates a file using the password provided and the encryption key that you make up
REM After you run the command you can open the text file and copy the Encrypted password to use with the /applyupdate command
REM EXAMPLE:dcu-cli /applyupdates -encryptedPassword="AcULCABWt6T8PPF0+G9g+iaXi4cUH+Sa3l2WxPzxARqfRS0R2j/QDsSfRpRGjlVv9axwO9viE7oo9AS4BA==" -encryptionKey="Key123"
REM **************************************************************************************************************************************************

%location%\dcu-cli /generateEncryptedPassword -EncryptionKey="Key123" -Password="password" -outputPath=C:\Temp


REM **************************************************************************************************************************************************
REM This option also creates and encrypted password but it echoes it back to the screen instead of producing a text file
REM After you run the command you can open the text file and copy the Encrypted password to use with the /applyupdate command
REM EXAMPLE:dcu-cli /applyupdates -encryptedPassword="AcULCABWt6T8PPF0+G9g+iaXi4cUH+Sa3l2WxPzxARqfRS0R2j/QDsSfRpRGjlVv9axwO9viE7oo9AS4BA==" -encryptionKey="Key123"
REM **************************************************************************************************************************************************

REM %location%\dcu-cli /generateEncryptedPassword -EncryptionKey=Key123 -Password=password





