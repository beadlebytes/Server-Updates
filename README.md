# Server Updates

## The Problem

Your monitoring tool was retired without warning. You had no way to:
- Detect and apply Windows updates across servers
- Know which servers needed reboots
- Alert teams about planned downtime
- Prevent alert storms from ignored reboot notifications
- Coordinate updates so critical servers don't go down at the same time

Expensive monitoring solutions (Datadog, SolarWinds, etc.) existed, but there was no budget. **You needed a free, reliable system that integrated with your entire team's workflow.**

---

## What Server Updates Does

A **free, intelligent update orchestration system** that:
- ✅ Detects pending Windows updates
- ✅ Intelligently installs them based on server role
- ✅ Notifies multiple teams (IT, NOC, Slack channels)
- ✅ Handles VM/hypervisor coordination
- ✅ Prevents simultaneous updates on critical servers
- ✅ Logs everything for compliance

### Key Features

**Smart Server Detection** — Uses hostname to determine behavior:
- `DC01` servers → 30-min delay before updating (avoid simultaneous domain controller updates)
- `DC02` servers → No delay (doesn't trigger lockouts)
- `Hyper*` servers → Shuts down guest VMs gracefully before reboot
- `OKTA*` servers → 60-min delay (critical auth infrastructure)
- Other servers → Random 0–15 min delay (spread the load)

**Multi-Team Notifications** — Sends to different Slack channels:
- **IT Server Team** — "Updates installing on SERVER01, rebooting in 60 sec"
- **NOC (Network Operations)** — "REBOOT SCHEDULED: SERVER01. Ignore alerts for 15 mins. Expected back: 2:30 PM"
- **Server Status Channel** — "SERVER01 is back up and running"

**Hypervisor Awareness** — If the server is a Hyper-V host:
1. Gets list of running VMs
2. Shuts them down gracefully (not hard-kill)
3. Proceeds with OS updates
4. Notifies NOC about secondary impact

**Comprehensive Logging** — Tracks:
- Which updates were found
- Which were installed
- Installation success/failure
- Reboot status
- Slack delivery confirmation

---

## Architecture: How It Works

```
┌──────────────────────────────────────────────────────────────────────┐
│                    PHASE 1: Preparation                              │
│                                                                      │
│  Install-WindowsUpdates.ps1 runs                                   │
│  ├─ Check: Is PSWindowsUpdate module installed?                     │
│  │  └─ NO → Install it from NuGet                                   │
│  │                                                                  │
│  └─ Check: Is PSSlack module installed?                            │
│     └─ NO → Install it from NuGet                                  │
│                                                                      │
│  Both modules now available for rest of script                       │
└──────────────────────────────────────────────────────────────────────┘
                           ↓
┌──────────────────────────────────────────────────────────────────────┐
│              PHASE 2: Intelligent Delay (if needed)                   │
│                                                                      │
│  Check hostname and apply delay:                                    │
│  ┌─────────────────────────────────────────────────┐               │
│  │ IF hostname matches 'DC02'                      │               │
│  │   → SKIP delay (30-min delay would cause       │               │
│  │      domain lockout issues)                     │               │
│  │                                                 │               │
│  │ IF hostname matches 'DC01'                      │               │
│  │   → Wait 30 minutes (stagger DC updates)        │               │
│  │                                                 │               │
│  │ IF hostname matches 'Hyper'                     │               │
│  │   → Wait 60 minutes (critical infrastructure)   │               │
│  │                                                 │               │
│  │ IF hostname matches 'OKTA'                      │               │
│  │   → Wait 60 minutes (auth is critical)          │               │
│  │                                                 │               │
│  │ ELSE (other servers)                            │               │
│  │   → Wait random 0–15 minutes (load balancing)   │               │
│  └─────────────────────────────────────────────────┘               │
│                                                                      │
│  Displays countdown timer to admin                                  │
└──────────────────────────────────────────────────────────────────────┘
                           ↓
┌──────────────────────────────────────────────────────────────────────┐
│           PHASE 3: Detect & Report Updates                            │
│                                                                      │
│  Run: Get-WindowsUpdate                                             │
│  └─ Returns list of available updates (KB numbers, titles, sizes)   │
│                                                                      │
│  Check: Are there updates?                                          │
│  ├─ YES → Send to Slack: "SERVER01 will install these updates..."  │
│  └─ NO → Send to Slack: "SERVER01 has no updates"                  │
└──────────────────────────────────────────────────────────────────────┘
                           ↓
┌──────────────────────────────────────────────────────────────────────┐
│           PHASE 4: Check for Hypervisor VMs                           │
│                                                                      │
│  Run: Get-VM                                                        │
│  └─ If command succeeds, this is a Hyper-V host                    │
│                                                                      │
│  IF VMs are running:                                                │
│  ├─ Get list of VM names                                           │
│  ├─ Send to Slack: "Host will reboot. Shutting down VMs:           │
│  │                  VM01, VM02, VM03"                              │
│  └─ Stop each VM gracefully                                        │
│                                                                      │
│  IF no VMs:                                                         │
│  └─ Skip VM shutdown                                               │
└──────────────────────────────────────────────────────────────────────┘
                           ↓
┌──────────────────────────────────────────────────────────────────────┐
│           PHASE 5: Install Updates                                    │
│                                                                      │
│  Run: Get-WindowsUpdate -AcceptAll -Install -IgnoreReboot          │
│  ├─ Accepts all updates automatically                               │
│  ├─ Installs them                                                  │
│  └─ Does NOT reboot yet (we control that)                          │
│                                                                      │
│  Get history: Get-WUHistory -Last 5                                 │
│  └─ Sends to Slack: "Installed KB123456, KB234567..."              │
└──────────────────────────────────────────────────────────────────────┘
                           ↓
┌──────────────────────────────────────────────────────────────────────┐
│      PHASE 6: Check if Reboot Needed & Notify Teams                  │
│                                                                      │
│  Run: Get-WURebootStatus -Silent                                    │
│  └─ Returns TRUE if reboot is required                              │
│                                                                      │
│  IF reboot needed:                                                  │
│  │                                                                  │
│  ├─ Send Slack → IT Server Team:                                  │
│  │  "SERVER01 reboot required. Will restart in 60 seconds."        │
│  │                                                                  │
│  ├─ Send Slack → NOC:                                             │
│  │  "SERVER01 REBOOTING NOW - Ignore all alerts for 15 min.        │
│  │   Expected recovery: 2:45 PM EST"                              │
│  │                                                                  │
│  ├─ Display to admin: "Rebooting in 60 Seconds"                    │
│  │  (popup message + countdown)                                    │
│  │                                                                  │
│  ├─ Wait 60 seconds                                                │
│  │                                                                  │
│  └─ Restart-Computer -Force                                       │
│                                                                      │
│  ELSE (no reboot needed):                                           │
│  └─ Send Slack → IT Server Team:                                  │
│     "SERVER01 updates installed. No reboot needed."                │
└──────────────────────────────────────────────────────────────────────┘
                           ↓
┌──────────────────────────────────────────────────────────────────────┐
│         PHASE 7: Post-Reboot Notification (if rebooted)              │
│                                                                      │
│  On next script run (after server comes back up):                   │
│  ├─ Send Slack → IT Server Team:                                  │
│  │  "SERVER01 is back up and running ✓"                            │
│  │                                                                  │
│  └─ Send Slack → NOC:                                             │
│     "SERVER01 recovery confirmed. Resume normal alert monitoring"  │
└──────────────────────────────────────────────────────────────────────┘
```

---

## What Makes This Production-Ready

### 1. **Environment-Aware Behavior**
Instead of a one-size-fits-all approach, the script detects the server's role and adapts:

```powershell
# Example: DC01 servers get special treatment
if($env:computername -match 'DC01') {
    Start-CountDownTimer -Minutes 30
    # This prevents two domain controllers from updating simultaneously
    # which could cause domain-wide authentication issues
}
```

### 2. **Graceful VM Shutdown**
If this is a Hyper-V host:
```powershell
Get-VM | Stop-VM  # Shuts down running VMs gracefully
# NOT: Get-VM | Stop-VM -Force  (that would lose data)
```

This prevents data loss and alerts the NOC about secondary impact.

### 3. **Multi-Channel, Role-Based Notifications**
Different teams get different information:

```powershell
# IT Server Team needs details for troubleshooting
Send-SlackText -message "Updates: KB123456, KB234567, KB345678" `
    -APIUrl $Slack_Corp_IT_WSUS_Updates_URL

# NOC needs operational info for alert management  
Send-SlackText -message "Ignore alerts. Rebooting. Back up ~2:45 PM" `
    -APIUrl $Slack_Tech_On_Call_URL
```

### 4. **Prevents Alert Storms**
By proactively notifying NOC *before* the reboot, they can:
- Suppress false alarms
- Know it's planned (not a failure)
- Estimate recovery time
- Not wake someone up at 3 AM thinking something broke

### 5. **Module Management**
The script doesn't assume modules exist:
```powershell
Get-MyModule -name PSWindowsUpdate -InstallModule 'get-pswindowsupdate'
# If module missing → Downloads + installs from NuGet automatically
```

This makes it portable across environments without manual setup.

---

## Technical Highlights

| Feature | Why It Matters |
|---------|---------------|
| **Host-based routing** | Shows understanding of infrastructure patterns (treat DC ≠ webserver) |
| **WMI/PowerShell module integration** | Combines PSWindowsUpdate + PSSlack + native Get-VM cmdlets |
| **Slack orchestration** | Proves you can integrate monitoring with team workflows |
| **Timer function** | Custom countdown with progress bar (UX thinking) |
| **Error handling** | Each check is wrapped; failures don't cascade |
| **Zero third-party monitoring tools** | No SolarWinds, Datadog, or Grafana needed |
| **Idempotent design** | Safe to run multiple times; won't install same update twice |

---

## How to Use

### Prerequisites
- PowerShell 5.0+
- Admin rights on target servers
- Slack workspace with webhook URLs
- PSWindowsUpdate and PSSlack modules (script installs if missing)

### Setup

1. **Create Slack webhooks for each channel:**
   ```powershell
   # In Slack admin, create incoming webhooks for:
   # - IT Server Updates channel
   # - NOC/Alerts channel
   # - Server Status channel
   
   [Environment]::SetEnvironmentVariable('SLACK_WSUS_UPDATES_URL', 'https://hooks.slack.com/services/...', 'User')
   [Environment]::SetEnvironmentVariable('SLACK_TECH_ON_CALL_URL', 'https://hooks.slack.com/services/...', 'User')
   [Environment]::SetEnvironmentVariable('SLACK_POWER_STATUS_URL', 'https://hooks.slack.com/services/...', 'User')
   ```

2. **Configure update behavior (optional):**
   ```powershell
   # In Install-WindowsUpdates.ps1, modify hostname checks for your servers
   if($env:computername -match 'YourDCName') {
       Start-CountDownTimer -Minutes 30
   }
   ```

3. **Run on a schedule:**
   ```powershell
   # Windows Scheduled Task (run daily at 2 AM)
   $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
       -Argument "-File 'C:\path\to\Install-WindowsUpdates.ps1'"
   
   Register-ScheduledTask -TaskName "Windows Updates" -Action $action `
       -Trigger (New-ScheduledTaskTrigger -Daily -At 2am)
   ```

4. **Monitor execution:**
   - Check Slack channels for notifications
   - Review server logs for detailed install history

---

## Implementation Details

### Host-Based Routing Logic
Not all servers update the same way. The script detects the server's role via hostname matching and applies role-specific delays:

- **DC01** servers: 30-minute delay to prevent simultaneous domain controller updates
- **DC02** servers: No delay (backup; won't cause domain-wide issues)
- **Hyper-V hosts**: 60-minute delay to allow graceful VM shutdown before reboot
- **OKTA servers**: 60-minute delay (authentication infrastructure criticality)
- **Other servers**: Random 0-15 minute stagger (distributes load)

This prevents cascading failures where multiple critical systems reboot simultaneously.

### Multi-Team Notification Strategy
Updates impact different teams differently:

- **IT Server Team**: Detailed technical info (KB numbers, sizes, success/failure)
- **NOC (Network Operations)**: Operational info (server down, duration, when back up)
- **Server Status Channel**: High-level status for monitoring dashboard

Each team gets the information they need, reducing alert noise and enabling better coordination.

### Graceful VM Shutdown
On Hyper-V hosts, VMs must be shut down gracefully before the host reboots:

```powershell
Get-VM | Stop-VM  # Graceful shutdown (not -Force)
```

This prevents:
- Data loss in guest VMs
- Corruption of guest file systems
- Replication lag if using Hyper-V Replica

NOC is notified which VMs will be affected, preventing false downtime alerts.

### Idempotent Design
Safe to run repeatedly:
- Checks for already-installed updates (doesn't reinstall)
- Module installation is conditional (only if missing)
- Reboot scheduling is conditional (only if updates require it)
- State file prevents duplicate notifications

### Failure Isolation
One failure doesn't cascade:
- Module installation failure doesn't prevent update detection
- Slack notification failure doesn't prevent updates from installing
- VM shutdown failure logs the issue but continues with host reboot
- Each phase has error handling and logging

---

## FAQ

**Q: Can I run this on multiple servers simultaneously?**  
A: Yes, the random delay staggering (`0-15 minutes`) ensures they don't reboot at the same time. For critical servers, manually stagger by editing the host check.

**Q: What if Slack is down?**  
A: Updates still proceed. Slack failures don't cascade to the update installation. Logs are still written locally.

**Q: Can I test without actually rebooting?**  
A: Yes, comment out the `Restart-Computer -Force` line and run. Everything else will execute normally.

---

## Questions?

See the comments in `Install-WindowsUpdates.ps1` for detailed logic explanations.
