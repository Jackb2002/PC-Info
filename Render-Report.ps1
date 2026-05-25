# Render-Report.ps1 — Generates a self-contained HTML report from a PC-Specs JSON file
param(
    [string]$JsonFile = ''
)

Set-StrictMode -Off
$ErrorActionPreference = 'Continue'

# ── Resolve input file ────────────────────────────────────────────────────────

if (-not $JsonFile) {
    $searchDir = if ($PSScriptRoot) { $PSScriptRoot } else { $PWD.Path }
    $JsonFile = Get-ChildItem -Path $searchDir -Filter 'PC-Specs-*.json' |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1 -ExpandProperty FullName
}
if (-not $JsonFile -or -not (Test-Path $JsonFile)) {
    Write-Error "No PC-Specs-*.json file found. Run Get-PCSpecs.ps1 first."
    exit 1
}

$data    = Get-Content $JsonFile -Raw | ConvertFrom-Json
$outFile = [System.IO.Path]::ChangeExtension($JsonFile, '.html')

Write-Host "Rendering: $JsonFile" -ForegroundColor Cyan

# ── Helpers ───────────────────────────────────────────────────────────────────

function HtmlEncode([string]$s) {
    [System.Net.WebUtility]::HtmlEncode($s)
}

# HtmlSafe: encodes plain text, but passes through values that are already HTML
function HtmlSafe($s) {
    $str = "$s"
    if ($str.TrimStart().StartsWith('<')) { $str } else { HtmlEncode $str }
}

function Badge([string]$text, [string]$type = 'neutral') {
    # type: ok | warn | error | neutral
    "<span class='badge badge-$type'>$(HtmlEncode $text)</span>"
}

function KV([string]$label, $value) {
    if ($null -eq $value -or "$value" -eq '') { return '' }
    "<tr><td class='kv-label'>$(HtmlEncode $label)</td><td class='kv-value'>$(HtmlSafe "$value")</td></tr>"
}

function KVTable([array]$rows) {
    "<table class='kv-table'>$($rows -join '')</table>"
}

function DataTable([string[]]$headers, $rows) {
    # Pipeline ForEach-Object { @($a,$b) } unrolls inner arrays — rechunk if needed
    $allRows = @($rows)
    if ($allRows.Count -gt 0 -and $allRows[0] -isnot [array] -and $headers.Length -gt 1) {
        $chunked = [System.Collections.Generic.List[object[]]]::new()
        for ($i = 0; $i -lt $allRows.Count; $i += $headers.Length) {
            $end = [math]::Min($i + $headers.Length - 1, $allRows.Count - 1)
            $chunked.Add($allRows[$i..$end])
        }
        $allRows = $chunked.ToArray()
    }
    $th = ($headers | ForEach-Object { "<th>$(HtmlEncode $_)</th>" }) -join ''
    $tbody = ($allRows | ForEach-Object {
        $cells = ($_ | ForEach-Object { "<td>$(HtmlSafe $_)</td>" }) -join ''
        "<tr>$cells</tr>"
    }) -join ''
    "<div class='table-wrap'><table class='data-table'><thead><tr>$th</tr></thead><tbody>$tbody</tbody></table></div>"
}

function Section([string]$id, [string]$title, [string]$body, [bool]$collapsed = $false) {
    $cls = if ($collapsed) { 'section-card collapsed' } else { 'section-card' }
    @"
<section id="$id" class="$cls">
  <h2 class="section-title" onclick="toggleSection(this)">
    <span class="toggle-icon">▶</span> $title
  </h2>
  <div class="section-body">$body</div>
</section>
"@
}

function SubSection([string]$title, [string]$body, [bool]$collapsed = $false) {
    $cls = if ($collapsed) { 'subsection collapsed' } else { 'subsection' }
    @"
<div class="$cls">
  <h3 class="subsection-title" onclick="toggleSection(this)">
    <span class="toggle-icon">▶</span> $title
  </h3>
  <div class="section-body">$body</div>
</div>
"@
}

function ErrorCard([string]$msg) {
    "<div class='error-card'>⚠ $( HtmlEncode $msg)</div>"
}

# ── Section renderers (stubs — filled in later tasks) ─────────────────────────

function Render-OS($d) {
    if ($d.error) { return ErrorCard $d.error }
    $sys = $data.System
    $rows = @(
        (KV 'OS Name'          $d.Caption),
        (KV 'Version'          $d.Version),
        (KV 'Build Number'     $d.BuildNumber),
        (KV 'Architecture'     $d.Architecture),
        (KV 'Install Date'     $d.InstallDate),
        (KV 'Last Boot'        $d.LastBoot),
        (KV 'Uptime'           $d.Uptime),
        (KV 'Registered User'  $d.RegisteredUser),
        (KV 'System Drive'     $d.SystemDrive),
        (KV 'Windows Dir'      $d.WindowsDir),
        (KV 'Serial Number'    $d.SerialNumber),
        (KV 'Locale'           $d.Locale),
        (KV 'MUI Languages'    ($d.MUILanguages -join ', ')),
        (KV 'Total Virtual RAM' "$($d.TotalVirtualMemoryGB) GB"),
        (KV 'Computer Name'    $sys.Name),
        (KV 'Manufacturer'     $sys.Manufacturer),
        (KV 'Model'            $sys.Model),
        (KV 'System Type'      $sys.SystemType),
        (KV 'Hyper-V Present'  $sys.HypervisorPresent),
        (KV 'Domain'           $sys.Domain)
    )
    KVTable $rows
}

function Render-BIOS($bios, $mb) {
    if ($bios.error) { return ErrorCard $bios.error }
    $biosRows = @(
        (KV 'Manufacturer'   $bios.Manufacturer),
        (KV 'Name'           $bios.Name),
        (KV 'Version'        $bios.Version),
        (KV 'SMBIOS Version' "$($bios.SMBIOSMajor).$($bios.SMBIOSMinor)"),
        (KV 'Release Date'   $bios.ReleaseDate),
        (KV 'Serial Number'  $bios.SerialNumber),
        (KV 'Secure Boot'    $bios.SecureBoot)
    )
    $mbRows = @(
        (KV 'Manufacturer'   $mb.Manufacturer),
        (KV 'Product'        $mb.Product),
        (KV 'Version'        $mb.Version),
        (KV 'Serial Number'  $mb.SerialNumber),
        (KV 'Status'         $mb.Status)
    )
    (SubSection 'BIOS / UEFI'  (KVTable $biosRows)) +
    (SubSection 'Motherboard'  (KVTable $mbRows))
}

function Render-CPU($d) {
    if ($d.error) { return ErrorCard $d.error }
    $out = ''
    foreach ($cpu in $d.Processors) {
        $coreRows = @(
            (KV 'Name'             $cpu.Name),
            (KV 'Manufacturer'     $cpu.Manufacturer),
            (KV 'Caption'          $cpu.Caption),
            (KV 'Architecture'     $cpu.Architecture),
            (KV 'Socket'           $cpu.Socket),
            (KV 'Cores'            $cpu.Cores),
            (KV 'Logical Procs'    $cpu.LogicalProcessors),
            (KV 'Threads/Core'     $cpu.ThreadsPerCore),
            (KV 'Max Clock'        "$($cpu.MaxClockMHz) MHz"),
            (KV 'Current Clock'    "$($cpu.CurrentClockMHz) MHz"),
            (KV 'External Clock'   "$($cpu.ExternalClockMHz) MHz"),
            (KV 'L2 Cache'         "$($cpu.L2CacheKB) KB"),
            (KV 'L3 Cache'         "$($cpu.L3CacheKB) KB"),
            (KV 'Voltage'          "$($cpu.CurrentVoltage) V"),
            (KV 'Current Load'     "$($cpu.LoadPct)%"),
            (KV 'Processor ID'     "<span class='mono'>$($cpu.ProcessorId)</span>"),
            (KV 'Status'           $cpu.Status)
        )
        $out += SubSection "CPU: $($cpu.Name)" (KVTable $coreRows)
    }
    if ($d.Registry) {
        $regRows = @(
            (KV 'Vendor'       $d.Registry.VendorIdentifier),
            (KV 'Identifier'   $d.Registry.Identifier),
            (KV 'Current MHz'  $d.Registry.MHz),
            (KV 'Feature Set'  "<span class='mono'>$($d.Registry.FeatureSet)</span>")
        )
        $out += SubSection 'Registry Details' (KVTable $regRows) $true
    }
    if ($d.CoreLoad -and $d.CoreLoad.Count) {
        $headers = @('Core', 'Load %')
        $rows = $d.CoreLoad | ForEach-Object { @($_.Core, "$($_.LoadPct)%") }
        $out += SubSection 'Per-Core Utilisation' (DataTable $headers $rows) $true
    }
    $out
}

function Render-Memory($d) {
    if ($d.error) { return ErrorCard $d.error }
    $summary = "<div class='dimm-grid'>" +
        "<div class='dimm-card'><div class='dimm-label'>Total RAM</div><div class='dimm-value'>$($d.TotalGB) GB</div></div>" +
        "<div class='dimm-card'><div class='dimm-label'>Available</div><div class='dimm-value'>$($d.AvailableGB) GB</div></div>" +
        "<div class='dimm-card'><div class='dimm-label'>In Use</div><div class='dimm-value'>$($d.InUseGB) GB</div></div>" +
        "</div><br>"

    $dimmHtml = ''
    foreach ($dimm in $d.DIMMs) {
        $rows = @(
            (KV 'Bank / Slot'      "$($dimm.BankLabel) / $($dimm.DeviceLocator)"),
            (KV 'Capacity'         "$($dimm.CapacityGB) GB"),
            (KV 'Speed'            "$($dimm.SpeedMHz) MHz (configured: $($dimm.ConfigSpeedMHz) MHz)"),
            (KV 'Type'             $dimm.MemoryType),
            (KV 'Form Factor'      $dimm.FormFactor),
            (KV 'Manufacturer'     $dimm.Manufacturer),
            (KV 'Part Number'      "<span class='mono'>$($dimm.PartNumber)</span>"),
            (KV 'Voltage'          "$($dimm.ConfigVoltage_mV) mV"),
            (KV 'Data Width'       "$($dimm.DataWidthBit)-bit")
        )
        $dimmHtml += SubSection "DIMM: $($dimm.DeviceLocator)" (KVTable $rows)
    }

    $arrayHtml = ''
    if ($d.Arrays -and $d.Arrays.Count) {
        $arr = $d.Arrays[0]
        $arrayRows = @(
            (KV 'Max Capacity'   "$($arr.MaxCapacityGB) GB"),
            (KV 'Total Slots'    $arr.TotalSlots),
            (KV 'ECC Type'       $arr.ECCType)
        )
        $arrayHtml = SubSection 'Memory Array' (KVTable $arrayRows)
    }

    $pfHeaders = @('Path','Allocated MB','Used MB','Peak MB')
    $pfRows    = $d.PageFiles | ForEach-Object { @($_.Path, $_.AllocatedMB, $_.UsedMB, $_.PeakMB) }

    $summary + $dimmHtml + $arrayHtml +
        (SubSection 'Page File' (DataTable $pfHeaders $pfRows))
}

function Render-GPU($d) {
    if ($d.error) { return ErrorCard $d.error }
    $out = ''
    foreach ($gpu in $d.GPUs) {
        $badge = if ($gpu.Status -eq 'OK') { Badge 'OK' 'ok' } else { Badge $gpu.Status 'error' }
        $rows = @(
            (KV 'Name'           "<span>$(HtmlEncode $gpu.Name)</span> $badge"),
            (KV 'Adapter RAM'    "$($gpu.AdapterRAMGB) GB"),
            (KV 'DAC Type'       $gpu.AdapterDACType),
            (KV 'Video Proc'     $gpu.VideoProcessor),
            (KV 'Driver Version' $gpu.DriverVersion),
            (KV 'Driver Date'    $gpu.DriverDate),
            (KV 'Resolution'     "$($gpu.ResolutionW) x $($gpu.ResolutionH)"),
            (KV 'Refresh Rate'   "$($gpu.RefreshRateHz) Hz (max: $($gpu.MaxRefreshHz) Hz)"),
            (KV 'Bits/Pixel'     $gpu.BitsPerPixel),
            (KV 'PNP Device ID'  "<span class='mono' style='font-size:11px'>$($gpu.PNPDeviceID)</span>")
        )
        $out += SubSection "GPU: $($gpu.Name)" (KVTable $rows)
    }
    if ($d.DxDiag -and ($d.DxDiag | Get-Member -MemberType NoteProperty -ErrorAction SilentlyContinue)) {
        $dxRows = $d.DxDiag.PSObject.Properties | ForEach-Object { KV $_.Name $_.Value }
        $out += SubSection 'DirectX Info' (KVTable $dxRows) $true
    }
    if ($d.Monitors -and $d.Monitors.Count) {
        $mHeaders = @('Name','Resolution','PPI X','PPI Y','Status')
        $mRows = $d.Monitors | ForEach-Object { @($_.Name, "$($_.WidthPx) x $($_.HeightPx)", $_.PpiX, $_.PpiY, $_.Status) }
        $out += SubSection 'Monitors' (DataTable $mHeaders $mRows)
    }
    $out
}
function Render-Storage($d) {
    if ($d.error) { return ErrorCard $d.error }

    $diskHeaders = @('Model','Interface','Size GB','Partitions','Firmware','Serial','Status')
    $diskRows = $d.PhysicalDisks | ForEach-Object {
        $badge = if ($_.Status -eq 'OK') { Badge 'OK' 'ok' } else { Badge $_.Status 'error' }
        @($_.Model, $_.Interface, $_.SizeGB, $_.Partitions, $_.Firmware, $_.SerialNumber, $badge)
    }

    $volHeaders = @('Drive','Label','FS','Size GB','Free GB','Used GB','% Free')
    $volRows = $d.LogicalDrives | ForEach-Object {
        $pct = $_.FreePct
        $badge = if ($pct -gt 20) { Badge "$pct%" 'ok' } elseif ($pct -gt 10) { Badge "$pct%" 'warn' } else { Badge "$pct%" 'error' }
        @($_.DeviceID, $_.VolumeName, $_.FileSystem, $_.SizeGB, $_.FreeGB, $_.UsedGB, $badge)
    }

    $healthOut = ''
    foreach ($pd in $d.Health) {
        $hBadge = if ($pd.HealthStatus -eq 'Healthy') { Badge 'Healthy' 'ok' } else { Badge $pd.HealthStatus 'warn' }
        $rows = @(
            (KV 'Media Type'    $pd.MediaType),
            (KV 'Bus Type'      $pd.BusType),
            (KV 'Health'        $hBadge),
            (KV 'Status'        $pd.OperationalStatus),
            (KV 'Size'          "$($pd.SizeGB) GB"),
            (KV 'Firmware'      $pd.Firmware),
            (KV 'Serial'        $pd.SerialNumber)
        )
        if ($pd.Reliability -and ($pd.Reliability | Get-Member -MemberType NoteProperty -ErrorAction SilentlyContinue)) {
            $r = $pd.Reliability
            $rows += (KV 'Temperature'   "$($r.TempC) C")
            $rows += (KV 'Wear'          "$($r.WearPct)%")
            $rows += (KV 'Power On Hrs'  $r.PowerOnHours)
        }
        $healthOut += SubSection "Health: $($pd.FriendlyName)" (KVTable $rows)
    }

    (SubSection 'Physical Disks'  (DataTable $diskHeaders $diskRows)) +
    (SubSection 'Logical Drives'  (DataTable $volHeaders  $volRows)) +
    $healthOut
}
function Render-Network($d) {
    if ($d.error) { return ErrorCard $d.error }

    $adapterHeaders = @('Name','MAC','Speed Mbps','Enabled')
    $adapterRows = $d.AllAdapters | ForEach-Object {
        $enBadge = if ($_.Enabled) { Badge 'Yes' 'ok' } else { Badge 'No' 'neutral' }
        @($_.Name, $_.MAC, $_.SpeedMbps, $enBadge)
    }

    $activeOut = ''
    foreach ($a in $d.ActiveAdapters) {
        $rows = @(
            (KV 'MAC'            $a.MAC),
            (KV 'IP Addresses'   ($a.IPAddresses -join ', ')),
            (KV 'Subnets'        ($a.Subnets -join ', ')),
            (KV 'Gateway'        ($a.DefaultGateway -join ', ')),
            (KV 'DNS Servers'    ($a.DNSServers -join ', ')),
            (KV 'DNS Domain'     $a.DNSDomain),
            (KV 'DHCP Enabled'   $a.DHCPEnabled),
            (KV 'DHCP Server'    $a.DHCPServer),
            (KV 'MTU'            $a.MTU)
        )
        $activeOut += SubSection "Active: $($a.Description)" (KVTable $rows)
    }

    $tcpHeaders = @('Local','Remote','State','Process')
    $tcpRows = $d.TCPConnections | Select-Object -First 100 | ForEach-Object {
        $stateBadge = switch ($_.State) {
            'Established' { Badge $_.State 'ok' }
            'Listen'      { Badge $_.State 'neutral' }
            'TimeWait'    { Badge $_.State 'warn' }
            default       { Badge $_.State 'neutral' }
        }
        @("$($_.LocalAddress):$($_.LocalPort)", "$($_.RemoteAddress):$($_.RemotePort)", $stateBadge, $_.Process)
    }

    $listenHeaders = @('Port','Address','Process','Protocol')
    $listenRows = $d.ListeningPorts | Sort-Object Port | ForEach-Object {
        $proto = if ($_.Protocol) { $_.Protocol } else { 'TCP' }
        @($_.Port, $_.Address, $_.Process, $proto)
    }

    $routeHeaders = @('Destination','Next Hop','Interface','Metric','Protocol')
    $routeRows = $d.RoutingTable | ForEach-Object { @($_.Destination, $_.NextHop, $_.InterfaceAlias, $_.Metric, $_.Protocol) }

    $arpHeaders = @('IP Address','MAC','State','Interface')
    $arpRows = $d.ARPNeighbours | ForEach-Object { @($_.IPAddress, $_.MAC, $_.State, $_.Interface) }

    $dnsHeaders = @('Entry','Type','TTL','Data')
    $dnsRows = $d.DNSCache | Select-Object -First 50 | ForEach-Object { @($_.Entry, $_.Type, $_.TTL, $_.Data) }

    (SubSection 'All Adapters'     (DataTable $adapterHeaders $adapterRows)) +
    $activeOut +
    (SubSection 'TCP Connections'  (DataTable $tcpHeaders  $tcpRows)     $true) +
    (SubSection 'Listening Ports'  (DataTable $listenHeaders $listenRows) $true) +
    (SubSection 'Routing Table'    (DataTable $routeHeaders $routeRows)   $true) +
    (SubSection 'ARP Neighbours'   (DataTable $arpHeaders   $arpRows)     $true) +
    (SubSection 'DNS Cache'        (DataTable $dnsHeaders   $dnsRows)     $true)
}
function Render-Peripherals($audio, $input, $chassis, $battery, $cache) {
    $audioHeaders = @('Name','Manufacturer','Status')
    $audioRows = $audio | ForEach-Object { @($_.Name, $_.Manufacturer, $_.Status) }

    $kbHeaders = @('Name','Layout','Function Keys')
    $kbRows = $input.Keyboards | ForEach-Object { @($_.Name, $_.Layout, $_.FunctionKeys) }

    $pdHeaders = @('Name','Manufacturer','Buttons','Hardware Type')
    $pdRows = $input.PointingDevices | ForEach-Object { @($_.Name, $_.Manufacturer, $_.Buttons, $_.HardwareType) }

    $chassisRows = @(
        (KV 'Manufacturer'   $chassis.Manufacturer),
        (KV 'Model'          $chassis.Model),
        (KV 'Serial'         $chassis.SerialNumber),
        (KV 'Chassis Types'  ($chassis.ChassisTypes -join ', ')),
        (KV 'Lock Present'   $chassis.LockPresent)
    )

    $battHtml = if ($battery.Present -eq $false) {
        "<p style='color:var(--muted)'>No battery (desktop system)</p>"
    } else {
        $rows = @($battery) | ForEach-Object {
            @(
                (KV 'Name'          $_.Name),
                (KV 'Chemistry'     $_.Chemistry),
                (KV 'Charge %'      "$($_.ChargeRemainingPct)%"),
                (KV 'Est. Run Time' "$($_.EstimatedRunTime_min) min")
            )
        }
        KVTable ($rows | ForEach-Object { $_ })
    }

    $cacheHeaders = @('Name','Size KB','Level','Associativity','Write Policy')
    $cacheRows = $cache | ForEach-Object { @($_.Name, $_.InstalledSizeKB, $_.Level, $_.Associativity, $_.WritePolicy) }

    (SubSection 'Audio Devices'      (DataTable $audioHeaders $audioRows)) +
    (SubSection 'Keyboards'          (DataTable $kbHeaders    $kbRows)) +
    (SubSection 'Pointing Devices'   (DataTable $pdHeaders    $pdRows)) +
    (SubSection 'Chassis'            (KVTable   $chassisRows)) +
    (SubSection 'Battery'            $battHtml) +
    (SubSection 'CPU Cache (SMBIOS)' (DataTable $cacheHeaders $cacheRows))
}
function Render-SystemState($d) {
    if ($d.error) { return ErrorCard $d.error }

    $svcHeaders = @('Name','Display Name','Status','Start Type')
    $svcRows = $d.Services | ForEach-Object {
        $badge = switch ($_.Status) {
            'Running' { Badge $_.Status 'ok' }
            'Stopped' { Badge $_.Status 'neutral' }
            default   { Badge $_.Status 'warn' }
        }
        @($_.Name, $_.DisplayName, $badge, $_.StartType)
    }

    $startupHeaders = @('Name','Command','Location')
    $startupRows = (@($d.StartupWMI) + @($d.StartupReg)) | ForEach-Object {
        @($_.Name, $_.Command, $_.Location)
    }

    $taskHeaders = @('Name','Path','State','Last Run','Last Result','Next Run')
    $taskRows = $d.ScheduledTasks | ForEach-Object {
        $sBadge = switch ($_.State) {
            'Ready'    { Badge $_.State 'ok' }
            'Running'  { Badge $_.State 'ok' }
            'Disabled' { Badge $_.State 'neutral' }
            default    { Badge $_.State 'warn' }
        }
        @($_.Name, $_.Path, $sBadge, $_.LastRunTime, $_.LastResult, $_.NextRunTime)
    }

    $procHeaders = @('Name','PID','Working Set MB','Private MB','CPU Time (s)','Start Time')
    $procRows = $d.TopProcesses | ForEach-Object {
        @($_.Name, $_.PID, $_.WorkingSetMB, $_.PrivateMB, $_.CPUTimeSec, $_.StartTime)
    }

    $evtHeaders = @('Time','Level','Log','Source','Event ID','Message')
    $evtRows = $d.EventLog | ForEach-Object {
        $lvlBadge = switch ($_.Level) {
            'Error'    { Badge $_.Level 'error' }
            'Critical' { Badge $_.Level 'error' }
            'Warning'  { Badge $_.Level 'warn' }
            default    { Badge $_.Level 'neutral' }
        }
        @($_.Time, $lvlBadge, $_.Log, $_.Source, $_.EventId, $_.Message)
    }

    (SubSection 'Services'        (DataTable $svcHeaders     $svcRows)     $true) +
    (SubSection 'Startup Entries' (DataTable $startupHeaders $startupRows) $true) +
    (SubSection 'Scheduled Tasks' (DataTable $taskHeaders    $taskRows)    $true) +
    (SubSection 'Top Processes'   (DataTable $procHeaders    $procRows)    $true) +
    (SubSection 'Event Log (7d)'  (DataTable $evtHeaders     $evtRows)     $true)
}
function Render-Security($d) {
    if ($d.error) { return ErrorCard $d.error }

    $defBadge = if ($d.Defender.RealTimeProtection) { Badge 'Active' 'ok' } else { Badge 'Disabled' 'error' }
    $defRows = @(
        (KV 'Real-Time Protection' $defBadge),
        (KV 'Antivirus'            $(if ($d.Defender.AntivirusEnabled)   { Badge 'Enabled' 'ok' } else { Badge 'Disabled' 'error' })),
        (KV 'Antispyware'          $(if ($d.Defender.AntispywareEnabled) { Badge 'Enabled' 'ok' } else { Badge 'Disabled' 'error' })),
        (KV 'AV Signature Ver'     $d.Defender.AVSignatureVersion),
        (KV 'AV Signature Date'    $d.Defender.AVSignatureDate),
        (KV 'Last Full Scan'       $d.Defender.LastFullScan),
        (KV 'Last Quick Scan'      $d.Defender.LastQuickScan),
        (KV 'Tamper Protection'    $(if ($d.Defender.TamperProtection) { Badge 'On' 'ok' } else { Badge 'Off' 'warn' }))
    )

    $fwHeaders = @('Profile','Enabled','Default Inbound','Default Outbound')
    $fwRows = $d.FWProfiles | ForEach-Object {
        $enBadge = if ($_.Enabled) { Badge 'Enabled' 'ok' } else { Badge 'Disabled' 'error' }
        @($_.Profile, $enBadge, $_.DefaultInbound, $_.DefaultOutbound)
    }

    $ruleHeaders = @('Name','Direction','Action','Profile','Group')
    $ruleRows = $d.FWRules | Select-Object -First 100 | ForEach-Object {
        $actBadge = if ($_.Action -eq 'Allow') { Badge $_.Action 'ok' } else { Badge $_.Action 'warn' }
        @($_.Name, $_.Direction, $actBadge, $_.Profile, $_.Group)
    }

    $blHeaders = @('Volume','Protection Status','Encryption','Lock Status')
    $blRows = $d.BitLocker | ForEach-Object {
        $protBadge = if ($_.ProtectionStatus -eq 'On') { Badge 'Protected' 'ok' } else { Badge $_.ProtectionStatus 'warn' }
        @($_.MountPoint, $protBadge, $_.EncryptionMethod, $_.LockStatus)
    }

    $userHeaders = @('Name','Enabled','Last Logon','Pwd Required','Never Expires')
    $userRows = $d.LocalUsers | ForEach-Object {
        $enBadge = if ($_.Enabled) { Badge 'Yes' 'ok' } else { Badge 'No' 'neutral' }
        @($_.Name, $enBadge, $_.LastLogon, $_.PasswordRequired, $_.NeverExpires)
    }

    $groupHeaders = @('Group','Members')
    $groupRows = $d.LocalGroups | ForEach-Object { @($_.Name, ($_.Members -join ', ')) }

    $uacBadge = if ($d.UAC.EnableLUA) { Badge 'Enabled' 'ok' } else { Badge 'Disabled' 'error' }
    $uacRows = @(
        (KV 'UAC Enabled'    $uacBadge),
        (KV 'Level'          "$($d.UAC.ConsentPromptBehaviorAdmin) - $($d.UAC.Description)"),
        (KV 'Secure Desktop' $d.UAC.PromptOnSecureDesktop)
    )

    (SubSection 'Windows Defender'  (KVTable $defRows)) +
    (SubSection 'Firewall Profiles' (DataTable $fwHeaders   $fwRows)) +
    (SubSection 'Firewall Rules'    (DataTable $ruleHeaders $ruleRows) $true) +
    (SubSection 'BitLocker'         (DataTable $blHeaders   $blRows)) +
    (SubSection 'Local Users'       (DataTable $userHeaders $userRows)) +
    (SubSection 'Local Groups'      (DataTable $groupHeaders $groupRows) $true) +
    (SubSection 'UAC'               (KVTable $uacRows))
}
function Render-DevEnv($d) {
    if ($d.error) { return ErrorCard $d.error }

    function VersionRow([string]$label, $ver) {
        if (-not $ver) { return KV $label (Badge 'Not found' 'neutral') }
        KV $label "<span class='mono'>$( HtmlEncode $ver)</span>"
    }

    $runtimeRows = @(
        (VersionRow 'Node.js'  $d.NodeVersion),
        (VersionRow 'npm'      $d.NpmVersion),
        (VersionRow 'Python'   $d.PythonVersion),
        (VersionRow 'pip'      $d.PipVersion),
        (VersionRow 'Java'     $d.JavaVersion),
        (VersionRow 'Go'       $d.GoVersion),
        (VersionRow 'rustc'    $d.RustcVersion),
        (VersionRow 'cargo'    $d.CargoVersion)
    )

    $sdkHeaders = @('.NET SDK')
    $sdkRows = $d.DotNetSDKs | ForEach-Object { @("$_") }

    $rtHeaders = @('.NET Runtime')
    $rtRows = $d.DotNetRuntimes | ForEach-Object { @("$_") }

    $vsHtml = ''
    if ($d.VisualStudio -and $d.VisualStudio.Count) {
        $vsHeaders = @('Version','Install Path')
        $vsRows = $d.VisualStudio | ForEach-Object { @($_.Version, $_.InstallPath) }
        $vsHtml = SubSection 'Visual Studio' (DataTable $vsHeaders $vsRows)
    }

    $extHeaders = @('Extension')
    $extRows = $d.VSCodeExtensions | ForEach-Object { @("$_") }

    $wslContent = if ($d.WSL -and $d.WSL.Count) {
        "<pre style='font-family:var(--mono);font-size:12px;color:var(--text)'>" +
        (HtmlEncode ($d.WSL -join "`n")) + "</pre>"
    } else { "<p style='color:var(--muted)'>WSL not present or no distros</p>" }
    $wslHtml = SubSection 'WSL Distros' $wslContent $true

    $gitRows = @()
    if ($d.GitConfig) {
        $gitRows = $d.GitConfig.PSObject.Properties | ForEach-Object { KV $_.Name "<span class='mono'>$( HtmlEncode $_.Value)</span>" }
    }

    $pathRows = $d.PathEntries | ForEach-Object {
        $isDup = $d.PathDuplicates -contains $_
        $badge = if ($isDup) { ' ' + (Badge 'duplicate' 'warn') } else { '' }
        "<tr><td class='kv-value'><span class='mono'>$(HtmlEncode $_)</span>$badge</td></tr>"
    }
    $pathHtml = "<table class='kv-table'>$($pathRows -join '')</table>"

    $envHeaders = @('Variable','Value')
    $envRows = @()
    if ($d.EnvVars) {
        $envRows = $d.EnvVars.PSObject.Properties | Sort-Object Name | ForEach-Object {
            @($_.Name, $_.Value)
        }
    }

    (SubSection 'Language Runtimes'  (KVTable $runtimeRows)) +
    (SubSection '.NET SDKs'          (DataTable $sdkHeaders $sdkRows) $true) +
    (SubSection '.NET Runtimes'      (DataTable $rtHeaders  $rtRows)  $true) +
    $vsHtml +
    (SubSection 'VS Code Extensions' (DataTable $extHeaders $extRows) $true) +
    $wslHtml +
    (SubSection 'Git Config'         (KVTable $gitRows)               $true) +
    (SubSection 'PATH Entries'       $pathHtml                        $true) +
    (SubSection 'Environment Vars'   (DataTable $envHeaders $envRows) $true)
}

function Render-Devices($d) {
    if ($d -isnot [array] -and $d.error) { return ErrorCard $d.error }
    $out = ''
    foreach ($group in $d) {
        $headers = @('Device Name','Status')
        $rows = $group.Devices | ForEach-Object {
            $badge = switch ($_.Status) {
                'OK'      { Badge 'OK'      'ok' }
                'Error'   { Badge 'Error'   'error' }
                'Unknown' { Badge 'Unknown' 'warn' }
                default   { Badge $_.Status 'neutral' }
            }
            @($_.Name, $badge)
        }
        $out += SubSection "$($group.Class) ($($group.Count))" (DataTable $headers $rows) $true
    }
    $out
}

function Render-Performance($d) {
    if ($d.error) { return ErrorCard $d.error }
    $rows = $d.PSObject.Properties | ForEach-Object {
        KV ($_.Name -replace '_', ' ') $_.Value
    }
    KVTable $rows
}

function Render-UpdatesSoftware($updates, $software) {
    $updHeaders = @('KB','Type','Installed','By')
    $updRows = $updates | ForEach-Object { @($_.HotFixID, $_.Description, $_.InstalledOn, $_.InstalledBy) }

    $swHeaders = @('Name','Version','Publisher','Install Date')
    $swRows = $software | Select-Object -First 200 | ForEach-Object { @($_.Name, $_.Version, $_.Publisher, $_.InstallDate) }

    (SubSection 'Windows Updates (last 20)' (DataTable $updHeaders $updRows)) +
    (SubSection 'Installed Software'        (DataTable $swHeaders  $swRows) $true)
}

# ── CSS ───────────────────────────────────────────────────────────────────────

$css = @'
:root {
  --bg:       #0f0f1a;
  --surface:  #1a1a2e;
  --card:     #16213e;
  --border:   #2a2a4a;
  --text:     #e0e0e0;
  --muted:    #888;
  --accent:   #4f9cf9;
  --ok:       #4caf50;
  --warn:     #ff9800;
  --err:      #f44336;
  --mono:     'Consolas','Courier New',monospace;
  --sidebar:  220px;
}
*, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }
body { font-family: 'Segoe UI', system-ui, sans-serif; font-size: 14px;
  background: var(--bg); color: var(--text); display: flex; min-height: 100vh; }

/* Sidebar */
#sidebar { width: var(--sidebar); min-height: 100vh; background: var(--surface);
  border-right: 1px solid var(--border); position: fixed; top: 0; left: 0;
  overflow-y: auto; padding: 16px 0; z-index: 100; }
.sidebar-logo { font-size: 11px; text-transform: uppercase; letter-spacing: 2px;
  color: var(--muted); padding: 0 16px 4px; }
.sidebar-machine { font-size: 15px; font-weight: 600; color: var(--accent);
  padding: 0 16px 16px; border-bottom: 1px solid var(--border); }
#sidebar ul { list-style: none; padding: 8px 0; }
#sidebar li a { display: block; padding: 7px 16px; color: var(--muted);
  text-decoration: none; font-size: 13px; transition: background .15s, color .15s; }
#sidebar li a:hover { background: var(--card); color: var(--text); }

/* Main */
#main { margin-left: var(--sidebar); flex: 1; padding: 24px; max-width: 1200px; }

/* Header */
.report-header { background: var(--card); border: 1px solid var(--border);
  border-radius: 8px; padding: 20px 24px; margin-bottom: 24px; }
.header-top { display: flex; gap: 16px; align-items: baseline; flex-wrap: wrap; margin-bottom: 12px; }
.machine-name { font-size: 22px; font-weight: 700; color: var(--accent); }
.os-name { font-size: 14px; color: var(--text); }
.collected { font-size: 12px; color: var(--muted); margin-left: auto; }
.pills { display: flex; flex-wrap: wrap; gap: 8px; }
.pill { background: var(--surface); border: 1px solid var(--border);
  border-radius: 20px; padding: 4px 12px; font-size: 12px; color: var(--text); }

/* Cards */
.section-card { background: var(--card); border: 1px solid var(--border);
  border-radius: 8px; margin-bottom: 16px; overflow: hidden; }
.section-title { padding: 14px 20px; cursor: pointer; font-size: 15px; font-weight: 600;
  display: flex; align-items: center; gap: 10px; user-select: none;
  border-bottom: 1px solid var(--border); transition: background .15s; }
.section-title:hover { background: rgba(255,255,255,.04); }
.toggle-icon { font-size: 10px; color: var(--muted); transition: transform .2s; display: inline-block; }
.section-card:not(.collapsed) .toggle-icon { transform: rotate(90deg); }
.section-body { padding: 16px 20px; }
.section-card.collapsed .section-body { display: none; }
.section-card.collapsed .section-title { border-bottom: none; }

/* Subsections */
.subsection { border: 1px solid var(--border); border-radius: 6px; margin-bottom: 12px; overflow: hidden; }
.subsection-title { padding: 10px 16px; cursor: pointer; font-size: 13px; font-weight: 600;
  background: rgba(255,255,255,.03); display: flex; align-items: center; gap: 8px;
  border-bottom: 1px solid var(--border); user-select: none; }
.subsection:not(.collapsed) .subsection-title .toggle-icon { transform: rotate(90deg); }
.subsection.collapsed .section-body { display: none; }
.subsection.collapsed .subsection-title { border-bottom: none; }

/* KV table */
.kv-table { border-collapse: collapse; width: 100%; margin-bottom: 8px; }
.kv-label { width: 220px; color: var(--muted); font-size: 12px; padding: 4px 12px 4px 0;
  vertical-align: top; white-space: nowrap; }
.kv-value { color: var(--text); font-size: 13px; padding: 4px 0; word-break: break-all; }

/* Data table */
.table-wrap { overflow-x: auto; margin-bottom: 8px; }
.data-table { border-collapse: collapse; width: 100%; font-size: 12px; }
.data-table th { background: var(--surface); color: var(--muted); font-weight: 600;
  text-align: left; padding: 6px 10px; border-bottom: 1px solid var(--border);
  white-space: nowrap; }
.data-table td { padding: 5px 10px; border-bottom: 1px solid rgba(255,255,255,.04);
  vertical-align: top; }
.data-table tr:hover td { background: rgba(255,255,255,.02); }

/* Badges */
.badge { display: inline-block; padding: 2px 8px; border-radius: 4px;
  font-size: 11px; font-weight: 600; }
.badge-ok      { background: rgba(76,175,80,.2);  color: var(--ok);   border: 1px solid var(--ok); }
.badge-warn    { background: rgba(255,152,0,.2);  color: var(--warn); border: 1px solid var(--warn); }
.badge-error   { background: rgba(244,67,54,.2);  color: var(--err);  border: 1px solid var(--err); }
.badge-neutral { background: rgba(255,255,255,.1);color: var(--text); border: 1px solid var(--border); }

/* Mono */
.mono { font-family: var(--mono); font-size: 12px; color: var(--accent); }

/* Error card */
.error-card { background: rgba(244,67,54,.1); border: 1px solid var(--err);
  border-radius: 6px; padding: 12px 16px; color: var(--err); font-size: 13px; }

/* Dimm grid */
.dimm-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(280px,1fr)); gap: 12px; }
.dimm-card { background: var(--surface); border: 1px solid var(--border); border-radius: 6px; padding: 12px 16px; }
.dimm-label { font-size: 11px; color: var(--muted); margin-bottom: 6px; text-transform: uppercase; letter-spacing: 1px; }
.dimm-value { font-size: 18px; font-weight: 700; color: var(--accent); }
.dimm-sub   { font-size: 11px; color: var(--muted); }
'@

# ── JS ────────────────────────────────────────────────────────────────────────

$js = @'
function toggleSection(el) {
    el.parentElement.classList.toggle('collapsed');
}
window.addEventListener('scroll', function() {
    var sections = document.querySelectorAll('section[id]');
    var links = document.querySelectorAll('#sidebar a');
    var scrollY = window.scrollY + 80;
    sections.forEach(function(sec) {
        var top = sec.offsetTop, height = sec.offsetHeight;
        if (scrollY >= top && scrollY < top + height) {
            links.forEach(function(a) { a.style.color = ''; });
            var link = document.querySelector('#sidebar a[href="#' + sec.id + '"]');
            if (link) link.style.color = '#4f9cf9';
        }
    });
});
'@

# ── Assemble header pills ─────────────────────────────────────────────────────

$machineName = HtmlEncode ($(if ($data.System.Name) { $data.System.Name } else { $env:COMPUTERNAME }))
$osName      = HtmlEncode ($(if ($data.OS.Caption)  { $data.OS.Caption  } else { 'Windows' }))
$collected   = HtmlEncode $data.CollectedAt

$pills = @()
if ($data.CPU.Name)              { $pills += "<span class='pill'>$($data.CPU.Name)</span>" }
if ($data.Memory.TotalGB)        { $pills += "<span class='pill'>$($data.Memory.TotalGB) GB RAM</span>" }
if ($data.GPU -and $data.GPU[0].Name) { $pills += "<span class='pill'>$($data.GPU[0].Name)</span>" }
if ($data.OS.Uptime)             { $pills += "<span class='pill'>Up $($data.OS.Uptime)</span>" }
$pillsHtml = $pills -join ' '

# ── Sidebar links ─────────────────────────────────────────────────────────────

$sidebarLinks = @(
    @('os',          'OS &amp; System'),
    @('bios',        'BIOS / Motherboard'),
    @('cpu',         'CPU'),
    @('memory',      'Memory'),
    @('gpu',         'GPU & Displays'),
    @('storage',     'Storage'),
    @('network',     'Network'),
    @('peripherals', 'Peripherals'),
    @('sysstate',    'System State'),
    @('security',    'Security'),
    @('devenv',      'Developer Env'),
    @('devices',     'Devices'),
    @('perf',        'Performance'),
    @('updates',     'Updates & Software')
) | ForEach-Object { "<li><a href='#$($_[0])'>$($_[1])</a></li>" }
$sidebarHtml = $sidebarLinks -join "`n"

# ── Build page ────────────────────────────────────────────────────────────────

$sections = @(
    (Section 'os'          'OS &amp; System'       (Render-OS         $data.OS)),
    (Section 'bios'        'BIOS / Motherboard'    (Render-BIOS       $data.BIOS $data.Motherboard)),
    (Section 'cpu'         'CPU'                   (Render-CPU        $data.CPU)),
    (Section 'memory'      'Memory'                (Render-Memory     $data.Memory)),
    (Section 'gpu'         'GPU &amp; Displays'    (Render-GPU        $data.GPU)),
    (Section 'storage'     'Storage'               (Render-Storage    $data.Storage)),
    (Section 'network'     'Network'               (Render-Network    $data.Network)),
    (Section 'peripherals' 'Peripherals'           (Render-Peripherals $data.Audio $data.Input $data.Chassis $data.Battery $data.CPUCache)),
    (Section 'sysstate'    'System State'          (Render-SystemState $data.SystemState) $true),
    (Section 'security'    'Security'              (Render-Security   $data.Security)),
    (Section 'devenv'      'Developer Environment' (Render-DevEnv     $data.DevEnv)),
    (Section 'devices'     'Devices'               (Render-Devices    $data.Devices) $true),
    (Section 'perf'        'Performance'           (Render-Performance $data.Performance)),
    (Section 'updates'     'Updates &amp; Software' (Render-UpdatesSoftware $data.Updates $data.Software) $true)
) -join "`n"

$html = @"
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <title>PC Specs — $machineName — $collected</title>
  <style>$css</style>
</head>
<body>
<nav id="sidebar">
  <div class="sidebar-logo">PC Specs</div>
  <div class="sidebar-machine">$machineName</div>
  <ul>$sidebarHtml</ul>
</nav>
<main id="main">
  <header class="report-header">
    <div class="header-top">
      <span class="machine-name">$machineName</span>
      <span class="os-name">$osName</span>
      <span class="collected">Collected: $collected</span>
    </div>
    <div class="pills">$pillsHtml</div>
  </header>
  $sections
</main>
<script>$js</script>
</body>
</html>
"@

$html | Out-File -FilePath $outFile -Encoding UTF8
Write-Host "Report: $outFile" -ForegroundColor Green
Start-Process $outFile
