<#
    .SYNOPSIS
    Will update the computer using windows update and notify on slack if the computer needs to reboot

    .DESCRIPTION
    It will install a 3rd party powershell module that is capable of managing windows updates. It will run the new updated module to install windows updates.
    It will install another 3rd party module to streamline powershell scripting with slack.  There is a webhook api that was made to allow messaging to certain channels.

    .EXAMPLE
    Install-WindowsUpdate
    Runs the script, it will download and install Windows updates but it will not restart the machine or notify NOC

    .EXAMPLE
    Install-WindowsUpdate -RestartComputer
    Runs the script, it will download and install Windows updates and it will restart the machine but not notify NOC

    .EXAMPLE
    Install-WindowsUpdate -RestartComputer -NotifyNoc
    Runs the script, it will download and install Windows updates and it will restart the machine and notify NOC on slack

    .NOTES
    Place additional notes here.

    .LINK
    URLs to related sites
    

    .INPUTS
    List of input types that are accepted by this function.

    .OUTPUTS
    List of output types produced by this function.
#>

[CmdletBinding()]
param(
  [switch]$RestartComputer,
  [switch]$NotifyNoc,
  [switch]$RandomStartTime
)
#region Variable
#Var
$LineBreak = @('
  #######################################'
)

# Slack webhook URL - set via environment variable for security
# Example: [Environment]::SetEnvironmentVariable('SLACK_WEBHOOK_URL', 'https://hooks.slack.com/services/YOUR_TEAM_ID/YOUR_CHANNEL_ID/YOUR_TOKEN', 'User')
$Slack_PoweredOn = $env:SLACK_WEBHOOK_URL

#endregion

#Fix Default TLS to use TLS 1.2 instead of 1.0
#https://www.eshlomo.us/check-and-update-powershell-tls-version/
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

#region Functions
#Timer used to offset multiple servers doing windows update at the same time
Function Get-MyModule
{
  [CmdletBinding()]
  Param
  (
    [string]$name,
    [string]$InstallModule
  )
  if(-not(Get-Module -Name $name))
  {
    if(Get-Module -ListAvailable |
      Where-Object -FilterScript {
        $_.name -eq $name
    })
    {
      Import-Module -Name $name
      $true
    } #end if module available then import
    else 
    {
      & $InstallModule
    } #module not available
  } # end if not module
  else 
  {
    Write-Verbose -Message "$name loaded already"
    $true
  } #module already loaded
} #end function get-MyModule

function Get-PSSlack
{
  [CmdletBinding()]
  Param()
  
  #Installed a trusted 3rd party module for powershell to script windows updates
  Write-Verbose -Message 'Installing Slack options for PowerShell'
  $null = Install-PackageProvider -Name NuGet -Force
  $null = Install-Module -Name PSSlack -Confirm:$false -Force
}

function Send-SlackText
{
  [CmdletBinding()]
  Param
  (
    [Parameter(Mandatory = $true, Position = 0)]
    $message, 
    [Parameter(Mandatory = $true, Position = 1)]
    $APIUrl
  )

  Write-Verbose -Message 'Sending slack message'

  Send-SlackMessage -Text "$message" -Uri $APIUrl
}


#endregion

#region Do Stuff
#Test Stuff First
#test to see if PSSlack is installed, if not than install the module
Get-MyModule -name PSSlack -InstallModule 'get-psslack' -Verbose
#test to see if PSWindowsUpdate is installed, if not than install the module
Get-MyModule -name PSWindowsUpdate -InstallModule 'get-pswindowsupdate' -Verbose

#Offset start of script to prevent multiple servers at a site rebooting at the same time


Send-SlackText -message "$env:computername is back up and running $LineBreak" -APIUrl $Slack_PoweredOn
#endregion