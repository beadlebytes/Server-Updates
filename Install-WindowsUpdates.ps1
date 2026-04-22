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
    Requires: Administrator privileges, PSWindowsUpdate module, PSSlack module
    Security: Slack webhook URLs must be configured as environment variables

    Environment Variables Required:
    - SLACK_WSUS_UPDATES_URL: Webhook for IT Server Updates channel
    - SLACK_TECH_ON_CALL_URL: Webhook for NOC/Alerts channel
    - SLACK_POWER_STATUS_URL: Webhook for Server Status channel

    .LINK
    https://github.com/PSWindowsUpdate/PSWindowsUpdate

    .INPUTS
    None. This script uses command-line switches only.

    .OUTPUTS
    Slack notifications to configured channels. Local logs in Windows Update history.
#>

[CmdletBinding()]
param(
  [switch]$RestartComputer,
  [switch]$NotifyNoc,
  [switch]$RandomStartTime
)
#region Variable
#Var
$LineBreak = @(
  '======================================='
)

# Slack webhook URLs - set via environment variables for security
# Example setup:
# [Environment]::SetEnvironmentVariable('SLACK_WSUS_UPDATES_URL', 'https://hooks.slack.com/services/YOUR_TEAM_ID/YOUR_CHANNEL_ID/YOUR_TOKEN', 'User')
# [Environment]::SetEnvironmentVariable('SLACK_TECH_ON_CALL_URL', 'https://hooks.slack.com/services/YOUR_TEAM_ID/YOUR_CHANNEL_ID/YOUR_TOKEN', 'User')
# [Environment]::SetEnvironmentVariable('SLACK_POWER_STATUS_URL', 'https://hooks.slack.com/services/YOUR_TEAM_ID/YOUR_CHANNEL_ID/YOUR_TOKEN', 'User')

$Slack_Corp_IT_WSUS_Updates_URL = $env:SLACK_WSUS_UPDATES_URL
$Slack_Tech_On_Call_URL = $env:SLACK_TECH_ON_CALL_URL
$Slack_PowerStatus = $env:SLACK_POWER_STATUS_URL

#endregion

#Fix Default TLS to use TLS 1.2 instead of 1.0
#https://www.eshlomo.us/check-and-update-powershell-tls-version/
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

#region Functions
#Timer used to offset multiple servers doing windows update at the same time
Function Start-CountDownTimer
{
  Param (

    [CmdletBinding()]
    [Parameter(Position = 0)]
    [ValidateNotNullOrEmpty()]
    [ValidatePattern('[0-9]*')]
    [int]$Seconds,

    [Parameter(Position = 1)]
    [ValidateNotNullOrEmpty()]
    [ValidatePattern('[0-9]*')]
    [int]$Minutes,

    [Parameter(Position = 2)]
    [ValidateNotNullOrEmpty()]
    [ValidatePattern('[0-9]*')]
    [int]$Hours

  )

  $Timer = 0
  $i = 1

  if (!$Seconds  -and !$Minutes -and !$Hours)
  {
    Write-Warning -Message 'No parameters were supplied, default is 1 minute'
    $Timer = New-TimeSpan -Minutes 1
    #Write-Error  -Message "At least one parameter is required" -RecommendedAction "Usage: Start-CountDownTimer -seconds 35" -Category NotSpecified -Exception "Missing one of the following parameters -Seconds, -Minutes, -Hours" -TargetObject "Missing Parameters"
  }





  Write-Verbose -Message 'Following values were supplied'
  Write-Verbose -Message "`nSeconds: $Seconds`nMinutes: $Minutes `nHours: $Hours"

  if ($Seconds)
  {
    Write-Verbose -Message "Adding $Seconds seconds to Timer"
    $Timer = New-TimeSpan -Seconds $Seconds
  }

  if ($Minutes)
  {
    Write-Verbose -Message "Adding $Minutes Mintues to Timer"
    $Timer += New-TimeSpan -Minutes $Minutes
  }

  if ($Hours)
  {
    Write-Verbose -Message "Adding $Hours Hours to Timer"
    $Timer += New-TimeSpan -Hours $Hours
  }

  Write-Verbose -Message "Total Timer Value: $Timer"


  Write-Verbose -Message 'Starting the progress bar'

  while ( $i -ne $Timer.TotalSeconds)
  {
    Write-Verbose -Message 'Calculating the percentage'
    $Percentage = [math]::Round($i/$Timer.TotalSeconds*100)

    Write-Verbose -Message "Percentage: $Percentage"

    Write-Verbose -Message 'Calculating total time remaining'
    $TimeDifference = $Timer - (New-TimeSpan -Seconds $i)

    Write-Verbose -Message "Time remaining $TimeDifference"

    Write-Progress -Activity "Time Remaining: $TimeDifference" -Status "Timer Progress $Percentage%" -PercentComplete $Percentage

    Write-Verbose -Message "Incrementing `$i($i) variable"
    $i++

    Write-Verbose -Message 'Adding 1 second sleep'
    Start-Sleep -Seconds 1
  }

  Write-Verbose -Message 'Marking progress bar done'
  Write-Progress -Activity "Time Remaining: $TimeDifference" -Status 'Done' -Completed
}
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

function Get-PSWindowsUpdate
{
  [CmdletBinding()]
  Param()

  #Installed a trusted 3rd party module for powershell to script windows updates
  Write-Verbose -Message 'Installing Windows Update options for PowerShell'
  $null = Install-PackageProvider -Name NuGet -Force
  $null = Install-Module -Name PSwindowsUpdate -Confirm:$false -Force
}

function install-updates
{
  [CmdletBinding()]
  Param()

  Write-Verbose -Message 'Checking for Windows Updates and installing'
  $updates = Get-WindowsUpdate
  $updates = $updates |
  Select-Object -Property KB, Title, size |
  Format-Table -AutoSize |
  Out-String -Width 180

  #Send Slack Message
  #If there are no updates ($updates is blank)
  if($updates -eq '')
  {
    & Send-SlackText -message "$LineBreak `n $env:computername has no updates" -APIUrl $Slack_Corp_IT_WSUS_Updates_URL
  }
  else
  {
    & Send-SlackText -message "$LineBreak `n $env:computername will install the following Windows Updates: $updates" -APIUrl $Slack_Corp_IT_WSUS_Updates_URL
  }

  Get-WindowsUpdate -AcceptAll -Install -IgnoreReboot

  $WUHistory = Get-WUHistory -Last 5 |
  Select-Object -Property KB, OperationName, Result, Date, Title |
  Format-Table |
  Out-String -Width 180

  Send-SlackText -message "$env:computername Last 5 Updates: $WUHistory" -APIUrl $Slack_Corp_IT_WSUS_Updates_URL
}

Function Test-WindowsUpdateReboot
{
  [CmdletBinding()]
  Param()
  if(Get-WURebootStatus -Silent)
  {
    Write-Verbose -Message 'Reboot Needed'
    & Send-SlackText -message "$env:computername Will need to reboot to apply Windows Updates. Please ignore any alerts." -APIUrl $Slack_Corp_IT_WSUS_Updates_URL
    if($NotifyNoc)
    #Let NOC know if a server needs a reboot
    {
      & Send-SlackText -message "Rebooting $env:computername please ignore alerts" -APIUrl $Slack_Tech_On_Call_URL
      & Send-SlackText -message "Rebooting $env:computername please ignore alerts $LineBreak" -APIUrl $Slack_PowerStatus

    }

    if($RestartComputer)
    {
      & Test-HyperV -Verbose
      & Send-SlackText -message "Rebooting $env:computername" -APIUrl $Slack_Corp_IT_WSUS_Updates_URL
      & msg.exe * Rebooting In 60 Seconds For Windows Updates
      Start-CountDownTimer -Seconds 60
      Restart-Computer -Force
    }

  }
  else
  {
    Write-Verbose -Message 'Reboot not needed'
    & Send-SlackText -message "$env:computername does not need a reboot." -APIUrl $Slack_Corp_IT_WSUS_Updates_URL
  }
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

Function Test-HyperV
{
  [CmdletBinding()]
  Param()
  if(Get-VM)
  {
    Write-Verbose -Message 'Hyper-V Running with VMs'
    Write-Verbose -Message 'Shutting down VMs'
    $VMs = Get-VM |
    Select-Object -Property name |
    Format-Table -HideTableHeaders |
    Out-String
    & Send-SlackText -message "$env:computername needs to reboot, this will also reboot the following VMs: $VMs" -APIUrl $Slack_Corp_IT_WSUS_Updates_URL
    Get-VM | Stop-VM
    if($NotifyNoc)
    {
      & Send-SlackText -message "$env:computername needs to reboot, this will also reboot the following VMs: $VMs" -APIUrl $Slack_Tech_On_Call_URL
    }
  }
  else
  {
    Write-Verbose -Message 'Hyper-V not running VMs'
  }
}

#endregion

#region Do Stuff
#Test Stuff First
#test to see if PSSlack is installed, if not than install the module
Get-MyModule -name PSSlack -InstallModule 'get-psslack' -Verbose
#test to see if PSWindowsUpdate is installed, if not than install the module
Get-MyModule -name PSWindowsUpdate -InstallModule 'get-pswindowsupdate' -Verbose

#Offset start of script to prevent multiple servers at a site rebooting at the same time
if($RandomStartTime)
{
  #DC02 servers get no timer
  if($env:computername -match 'DC02')
  {
    Write-Verbose -Message 'DC02 Servers skip countdown timer'
  }
  #DC01 servers get 30 Min timer
  if($env:computername -match 'DC01')
  {
    Start-CountDownTimer -Minutes 30
  }
  #Hyper servers get 30 Min timer
  if($env:computername -match 'Hyper')
  {
    Start-CountDownTimer -Minutes 60
  }
   #Okta servers get 30 Min timer
  if($env:computername -match 'OKTA')
  {
    Start-CountDownTimer -Minutes 60
  }
  else
  {
    Start-CountDownTimer -Minutes (Get-Random -Minimum 0 -Maximum 15)
  }
}
#Install Windows Updates
install-updates -Verbose

#Check if reboot is needed and notify teams
Test-WindowsUpdateReboot -Verbose

#endregion