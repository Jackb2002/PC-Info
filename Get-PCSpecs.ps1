# Comprehensive PC Spec Collector

$Divider = "=" * 70
$SubDiv  = "-" * 50

function Section($title) {
    Write-Host ""
    Write-Host $Divider -ForegroundColor Cyan
    Write-Host "  $title" -ForegroundColor Yellow
    Write-Host $Divider -ForegroundColor Cyan
}
function SubSection($title) {
    Write-Host ""
    Write-Host "  $SubDiv" -ForegroundColor DarkCyan
    Write-Host "  $title" -ForegroundColor Green
    Write-Host "  $SubDiv" -ForegroundColor DarkCyan
}
function Row($label, $value) {
    if ($null -ne $value -and "$value" -ne "") {
        Write-Host ("    {0,-40} {1}" -f "${label}:", $value)
    }
}
function BytesToGB($bytes) {
    if ($null -eq $bytes -or $bytes -eq 0) { return "N/A" }
    return "{0:N2} GB" -f ($bytes / 1GB)
}

# ============================================================
Section "OPERATING SYSTEM"
# ============================================================
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS

Row "OS Name"              $os.Caption
Row "Version"              $os.Version
Row "Build Number"         $os.BuildNumber
Row "Architecture"         $os.OSArchitecture
Row "Install Date"         $os.InstallDate.ToString("yyyy-MM-dd HH:mm:ss")
Row "Last Boot"            $os.LastBootUpTime.ToString("yyyy-MM-dd HH:mm:ss")
Row "Uptime"               ([string]((Get-Date) - $os.LastBootUpTime)).Split('.')[0]
Row "Registered User"      $os.RegisteredUser
Row "Organization"         $os.Organization
Row "System Drive"         $os.SystemDrive
Row "Windows Dir"          $os.WindowsDirectory
Row "System Dir"           $os.SystemDirectory
Row "Serial Number"        $os.SerialNumber
Row "Locale"               $os.Locale
Row "MUI Languages"        ($os.MUILanguages -join ", ")
Row "Total Virtual Memory" (BytesToGB ($os.TotalVirtualMemorySize * 1KB))
Row "Total Swap Space"     (BytesToGB ($os.TotalSwapSpaceSize * 1KB))

# ============================================================
Section "COMPUTER SYSTEM"
# ============================================================
Row "Computer Name"        $cs.Name
Row "Domain / Workgroup"   $cs.Domain
Row "Manufacturer"         $cs.Manufacturer
Row "Model"                $cs.Model
Row "System Type"          $cs.SystemType
Row "Total RAM"            (BytesToGB $cs.TotalPhysicalMemory)
Row "Number of Processors" $cs.NumberOfProcessors
Row "Logical Processors"   $cs.NumberOfLogicalProcessors
Row "Hyper-V Present"      $cs.HypervisorPresent
Row "Power State"          $cs.PowerState

# ============================================================
Section "BIOS / UEFI"
# ============================================================
Row "BIOS Manufacturer"    $bios.Manufacturer
Row "BIOS Name"            $bios.Name
Row "BIOS Version"         ($bios.BIOSVersion -join ", ")
Row "BIOS Release Date"    $bios.ReleaseDate.ToString("yyyy-MM-dd")
Row "BIOS Serial Number"   $bios.SerialNumber
Row "SMBIOSBIOSVersion"    $bios.SMBIOSBIOSVersion
Row "SMBIOSMajorVersion"   $bios.SMBIOSMajorVersion
Row "SMBIOSMinorVersion"   $bios.SMBIOSMinorVersion
Row "Primary BIOS"         $bios.PrimaryBIOS

try {
    $sb = Confirm-SecureBootUEFI 2>$null
    Row "Secure Boot"      $sb
} catch { Row "Secure Boot" "N/A (non-UEFI or insufficient privilege)" }

# ============================================================
Section "MOTHERBOARD / BASEBOARD"
# ============================================================
$mb = Get-CimInstance Win32_BaseBoard
Row "Manufacturer"         $mb.Manufacturer
Row "Product"              $mb.Product
Row "Version"              $mb.Version
Row "Serial Number"        $mb.SerialNumber
Row "Hosting Board"        $mb.HostingBoard
Row "Status"               $mb.Status

# ============================================================
Section "PROCESSOR(S)"
# ============================================================
$cpus = Get-CimInstance Win32_Processor
foreach ($cpu in $cpus) {
    SubSection "CPU: $($cpu.Name)"

    $archMap = @{0="x86"; 1="MIPS"; 2="Alpha"; 3="PowerPC"; 5="ARM"; 6="Itanium"; 9="x64"}
    $archStr = if ($archMap.ContainsKey([int]$cpu.Architecture)) { $archMap[[int]$cpu.Architecture] } else { "$($cpu.Architecture)" }

    Row "Device ID"                $cpu.DeviceID
    Row "Manufacturer"             $cpu.Manufacturer
    Row "Caption"                  $cpu.Caption
    Row "Architecture"             $archStr
    Row "Socket Designation"       $cpu.SocketDesignation
    Row "Number of Cores"          $cpu.NumberOfCores
    Row "Number of Enabled Cores"  $cpu.NumberOfEnabledCore
    Row "Logical Processors"       $cpu.NumberOfLogicalProcessors
    Row "Threads per Core"         ([math]::Round($cpu.NumberOfLogicalProcessors / $cpu.NumberOfCores, 1))
    Row "Max Clock Speed"          "$($cpu.MaxClockSpeed) MHz"
    Row "Current Clock Speed"      "$($cpu.CurrentClockSpeed) MHz"
    Row "External Clock"           "$($cpu.ExtClockSpeed) MHz (FSB/Bus)"
    Row "L2 Cache Size"            "$($cpu.L2CacheSize) KB"
    Row "L3 Cache Size"            "$($cpu.L3CacheSize) KB"
    Row "Current Voltage"          "$($cpu.CurrentVoltage / 10.0) V"
    Row "Status"                   $cpu.Status
    Row "Current Load %"           "$($cpu.LoadPercentage)%"
    Row "ProcessorId"              $cpu.ProcessorId
    Row "Characteristics"          $cpu.Characteristics
}

SubSection "CPU Features (via Registry)"
$cpuRegPath = "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0"
try {
    $cpuReg = Get-ItemProperty $cpuRegPath
    Row "~MHz"                     $cpuReg.'~MHz'
    Row "VendorIdentifier"         $cpuReg.VendorIdentifier
    Row "Identifier"               $cpuReg.Identifier
    Row "ProcessorNameString"      $cpuReg.ProcessorNameString
    Row "FeatureSet"               ("0x{0:X8}" -f $cpuReg.FeatureSet)
} catch { Row "Registry CPU Info" "Unavailable" }

SubSection "Per-Core Utilization (1-second sample)"
try {
    $coreCounters = Get-Counter "\Processor(*)\% Processor Time" -SampleInterval 1 -MaxSamples 2
    $latest = $coreCounters.CounterSamples | Where-Object { $_.InstanceName -ne "_total" }
    foreach ($c in ($latest | Sort-Object InstanceName)) {
        Row "Core $($c.InstanceName)" ("{0:N1}%" -f $c.CookedValue)
    }
} catch { Row "Per-Core Counters" "Unavailable" }

# ============================================================
Section "MEMORY (RAM)"
# ============================================================
$totalRam = $cs.TotalPhysicalMemory
Row "Total Physical RAM"   (BytesToGB $totalRam)
$avail = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1KB
Row "Available RAM"        (BytesToGB $avail)
Row "In Use"               (BytesToGB ($totalRam - $avail))

SubSection "Memory Modules (DIMMs)"
$dimms = Get-CimInstance Win32_PhysicalMemory
$slotNum = 0
foreach ($d in $dimms) {
    Write-Host ""
    Write-Host ("    [DIMM {0} - {1}]" -f $slotNum, $d.DeviceLocator) -ForegroundColor Magenta

    $memTypeMap = @{11="FEPROM"; 12="EPROM"; 13="CDRAM"; 14="3DRAM"; 15="SDRAM"; 16="SGRAM";
                    17="RDRAM"; 18="DDR"; 19="DDR2"; 20="DDR2 FB-DIMM"; 24="DDR3";
                    26="DDR4"; 34="DDR5"}
    $memTypeStr = if ($memTypeMap.ContainsKey([int]$d.SMBIOSMemoryType)) { $memTypeMap[[int]$d.SMBIOSMemoryType] } else { "Type $($d.SMBIOSMemoryType)" }

    $ffMap = @{8="DIMM"; 12="SO-DIMM"; 13="TSOP"; 9="Proprietary Card"}
    $ffStr = if ($ffMap.ContainsKey([int]$d.FormFactor)) { $ffMap[[int]$d.FormFactor] } else { "$($d.FormFactor)" }

    Row "  Bank Label"          $d.BankLabel
    Row "  Device Locator"      $d.DeviceLocator
    Row "  Capacity"            (BytesToGB $d.Capacity)
    Row "  Speed"               "$($d.Speed) MHz"
    Row "  Configured Speed"    "$($d.ConfiguredClockSpeed) MHz"
    Row "  Memory Type"         $memTypeStr
    Row "  Form Factor"         $ffStr
    Row "  Manufacturer"        $d.Manufacturer
    Row "  Part Number"         $d.PartNumber.Trim()
    Row "  Serial Number"       $d.SerialNumber
    Row "  Data Width"          "$($d.DataWidth)-bit"
    Row "  Total Width"         "$($d.TotalWidth)-bit (incl. ECC)"
    Row "  Configured Voltage"  "$($d.ConfiguredVoltage) mV"
    Row "  Min Voltage"         "$($d.MinVoltage) mV"
    Row "  Max Voltage"         "$($d.MaxVoltage) mV"
    Row "  Interleave Position" $d.InterleavePosition
    $slotNum++
}

SubSection "Memory Array"
$memArrays = Get-CimInstance Win32_PhysicalMemoryArray
foreach ($ma in $memArrays) {
    $eccMap = @{1="Other"; 2="Unknown"; 3="None"; 4="Parity"; 5="Single-bit ECC"; 6="Multi-bit ECC"; 7="CRC"}
    $eccStr = if ($eccMap.ContainsKey([int]$ma.MemoryErrorCorrection)) { $eccMap[[int]$ma.MemoryErrorCorrection] } else { "$($ma.MemoryErrorCorrection)" }
    Row "Tag"               $ma.Tag
    Row "Max Capacity"      (BytesToGB ($ma.MaxCapacity * 1KB))
    Row "Total Slots"       $ma.MemoryDevices
    Row "ECC Type"          $eccStr
    Row "Location"          $ma.Location
}

SubSection "Page File"
$pf = Get-CimInstance Win32_PageFileUsage
foreach ($p in $pf) {
    Row "Path"              $p.Name
    Row "  Allocated"       "$($p.AllocatedBaseSize) MB"
    Row "  Current Usage"   "$($p.CurrentUsage) MB"
    Row "  Peak Usage"      "$($p.PeakUsage) MB"
}

# ============================================================
Section "VIDEO / GPU"
# ============================================================
$gpus = Get-CimInstance Win32_VideoController
foreach ($gpu in $gpus) {
    SubSection "GPU: $($gpu.Name)"
    Row "Name"                  $gpu.Name
    Row "Device ID"             $gpu.PNPDeviceID
    Row "Adapter RAM"           (BytesToGB $gpu.AdapterRAM)
    Row "Adapter DAC Type"      $gpu.AdapterDACType
    Row "Driver Version"        $gpu.DriverVersion
    Row "Driver Date"           $gpu.DriverDate.ToString("yyyy-MM-dd")
    Row "Video Processor"       $gpu.VideoProcessor
    Row "Current Resolution"    "$($gpu.CurrentHorizontalResolution) x $($gpu.CurrentVerticalResolution)"
    Row "Current Refresh Rate"  "$($gpu.CurrentRefreshRate) Hz"
    Row "Max Refresh Rate"      "$($gpu.MaxRefreshRate) Hz"
    Row "Min Refresh Rate"      "$($gpu.MinRefreshRate) Hz"
    Row "Current Bits/Pixel"    $gpu.CurrentBitsPerPixel
    Row "Availability"          $gpu.Availability
    Row "Status"                $gpu.Status
    Row "Color Table Entries"   $gpu.ColorTableEntries
    Row "Spec Version"          $gpu.SpecificationVersion
}

SubSection "Display Monitors"
$monitors = Get-CimInstance Win32_DesktopMonitor
foreach ($m in $monitors) {
    Row "Monitor Name"          $m.Name
    Row "  PNP Device ID"       $m.PNPDeviceID
    Row "  Screen Width"        "$($m.ScreenWidth) px"
    Row "  Screen Height"       "$($m.ScreenHeight) px"
    Row "  Pixels/X Inch"       $m.PixelsPerXLogicalInch
    Row "  Pixels/Y Inch"       $m.PixelsPerYLogicalInch
    Row "  Monitor Type"        $m.MonitorType
    Row "  Status"              $m.Status
}

# ============================================================
Section "STORAGE DEVICES"
# ============================================================
SubSection "Physical Disks"
$disks = Get-CimInstance Win32_DiskDrive
foreach ($disk in $disks) {
    Write-Host ""
    Write-Host ("    [Disk {0}] {1}" -f $disk.Index, $disk.Model) -ForegroundColor Magenta
    Row "  Model"               $disk.Model
    Row "  Manufacturer"        $disk.Manufacturer
    Row "  Serial Number"       $disk.SerialNumber.Trim()
    Row "  Interface Type"      $disk.InterfaceType
    Row "  Media Type"          $disk.MediaType
    Row "  Firmware Revision"   $disk.FirmwareRevision.Trim()
    Row "  Size"                (BytesToGB $disk.Size)
    Row "  Partitions"          $disk.Partitions
    Row "  Bytes/Sector"        $disk.BytesPerSector
    Row "  Sectors/Track"       $disk.SectorsPerTrack
    Row "  Total Sectors"       $disk.TotalSectors
    Row "  Total Cylinders"     $disk.TotalCylinders
    Row "  Status"              $disk.Status
    Row "  PNP Device ID"       $disk.PNPDeviceID
}

SubSection "Logical Drives"
$volumes = Get-CimInstance Win32_LogicalDisk | Where-Object { $_.DriveType -ne 5 }
foreach ($v in $volumes) {
    Write-Host ""
    Write-Host ("    [Drive {0}]" -f $v.DeviceID) -ForegroundColor Magenta
    $dtMap = @{0="Unknown"; 1="No Root Dir"; 2="Removable"; 3="Local"; 4="Network"; 5="CD-ROM"; 6="RAM"}
    $dtStr = if ($dtMap.ContainsKey([int]$v.DriveType)) { $dtMap[[int]$v.DriveType] } else { "$($v.DriveType)" }
    Row "  Volume Name"         $v.VolumeName
    Row "  Drive Type"          $dtStr
    Row "  File System"         $v.FileSystem
    Row "  Size"                (BytesToGB $v.Size)
    Row "  Free Space"          (BytesToGB $v.FreeSpace)
    Row "  Used Space"          (BytesToGB ($v.Size - $v.FreeSpace))
    if ($v.Size -gt 0) {
        Row "  % Free"          ("{0:N1}%" -f ($v.FreeSpace / $v.Size * 100))
    }
    Row "  Volume Serial"       $v.VolumeSerialNumber
}

SubSection "Disk Partitions"
$parts = Get-CimInstance Win32_DiskPartition
foreach ($p in $parts) {
    Row $p.Name ("Size: " + (BytesToGB $p.Size) + "  |  Type: $($p.Type)  |  Bootable: $($p.Bootable)  |  Boot: $($p.BootPartition)  |  Primary: $($p.PrimaryPartition)")
}

SubSection "Physical Disk Health (Storage Module)"
try {
    $pds = Get-PhysicalDisk
    foreach ($pd in $pds) {
        Write-Host ""
        Write-Host ("    [PhysicalDisk {0}] {1}" -f $pd.DeviceId, $pd.FriendlyName) -ForegroundColor Magenta
        Row "  Media Type"          $pd.MediaType
        Row "  Bus Type"            $pd.BusType
        Row "  Health Status"       $pd.HealthStatus
        Row "  Operational Status"  $pd.OperationalStatus
        Row "  Size"                (BytesToGB $pd.Size)
        Row "  Allocated Size"      (BytesToGB $pd.AllocatedSize)
        Row "  Physical Location"   $pd.PhysicalLocation
        Row "  Usage"               $pd.Usage
        Row "  Spindle Speed"       $pd.SpindleSpeed
        Row "  Firmware"            $pd.FirmwareVersion
        Row "  Manufacturer"        $pd.Manufacturer
        Row "  Model"               $pd.Model
        Row "  Serial Number"       $pd.SerialNumber

        try {
            $rel = $pd | Get-StorageReliabilityCounter -ErrorAction Stop
            Row "  Temperature"         "$($rel.Temperature) °C"
            Row "  Wear %"              $rel.Wear
            Row "  Power On Hours"      $rel.PowerOnHours
            Row "  Read Errors Total"   $rel.ReadErrorsTotal
            Row "  Write Errors Total"  $rel.WriteErrorsTotal
            Row "  Read Latency Max"    "$($rel.ReadLatencyMax) ms"
            Row "  Write Latency Max"   "$($rel.WriteLatencyMax) ms"
        } catch { Row "  Reliability" "Not available for this disk" }
    }
} catch { Row "Physical Disk Cmdlets" "Unavailable" }

# ============================================================
Section "NETWORK ADAPTERS"
# ============================================================
SubSection "All Network Adapters"
$allNics = Get-CimInstance Win32_NetworkAdapter | Sort-Object NetConnectionID
foreach ($a in $allNics) {
    $speedStr = if ($a.Speed) { "{0:N0} Mbps" -f ($a.Speed / 1MB) } else { "N/A" }
    Row "$($a.Name)" "MAC: $($a.MACAddress)  |  Speed: $speedStr  |  Enabled: $($a.NetEnabled)"
}

SubSection "Active IP-Enabled Adapters"
$nics = Get-CimInstance Win32_NetworkAdapterConfiguration | Where-Object { $_.IPEnabled -eq $true }
foreach ($nic in $nics) {
    Write-Host ""
    Write-Host ("    [Adapter {0}] {1}" -f $nic.Index, $nic.Description) -ForegroundColor Magenta
    Row "  MAC Address"         $nic.MACAddress
    Row "  IP Addresses"        ($nic.IPAddress -join ", ")
    Row "  Subnet Masks"        ($nic.IPSubnet -join ", ")
    Row "  Default Gateway"     ($nic.DefaultIPGateway -join ", ")
    Row "  DNS Servers"         ($nic.DNSServerSearchOrder -join ", ")
    Row "  DNS Domain"          $nic.DNSDomain
    Row "  DHCP Enabled"        $nic.DHCPEnabled
    Row "  DHCP Server"         $nic.DHCPServer
    Row "  WINS Primary"        $nic.WINSPrimaryServer
    Row "  MTU"                 $nic.MTU
}

# ============================================================
Section "AUDIO DEVICES"
# ============================================================
$audio = Get-CimInstance Win32_SoundDevice
foreach ($a in $audio) {
    Row "Device"            $a.Name
    Row "  Manufacturer"    $a.Manufacturer
    Row "  Status"          $a.Status
    Row "  Device ID"       $a.PNPDeviceID
}

# ============================================================
Section "INPUT DEVICES"
# ============================================================
SubSection "Keyboards"
$kbs = Get-CimInstance Win32_Keyboard
foreach ($k in $kbs) {
    Row "Keyboard"          "$($k.Name)  |  Layout: $($k.Layout)  |  Function Keys: $($k.NumberOfFunctionKeys)"
}

SubSection "Pointing Devices"
$mice = Get-CimInstance Win32_PointingDevice
foreach ($m in $mice) {
    Row "Device"            $m.Name
    Row "  Manufacturer"    $m.Manufacturer
    Row "  Buttons"         $m.NumberOfButtons
    Row "  Hardware Type"   $m.HardwareType
    Row "  Resolution"      "$($m.Resolution) points/cm"
    Row "  Device ID"       $m.PNPDeviceID
}

# ============================================================
Section "SYSTEM ENCLOSURE / CHASSIS"
# ============================================================
$chassis = Get-CimInstance Win32_SystemEnclosure
foreach ($c in $chassis) {
    Row "Manufacturer"      $c.Manufacturer
    Row "Model"             $c.Model
    Row "Serial Number"     $c.SerialNumber
    Row "SMBIOSAssetTag"    $c.SMBIOSAssetTag
    Row "Chassis Types"     ($c.ChassisTypes -join ", ")
    Row "Lock Present"      $c.LockPresent
    Row "Audible Alarm"     $c.AudibleAlarm
}

# ============================================================
Section "BATTERY"
# ============================================================
$batteries = Get-CimInstance Win32_Battery
if ($batteries) {
    foreach ($b in $batteries) {
        Row "Name"              $b.Name
        Row "Chemistry"         $b.Chemistry
        Row "Design Capacity"   "$($b.DesignCapacity) mWh"
        Row "Full Charge"       "$($b.FullChargeCapacity) mWh"
        Row "Charge %"          "$($b.EstimatedChargeRemaining)%"
        Row "Estimated Run Time" "$($b.EstimatedRunTime) min"
        Row "Status"            $b.BatteryStatus
        Row "Voltage"           "$($b.DesignVoltage) mV"
    }
} else {
    Write-Host "    No battery detected (desktop system)" -ForegroundColor DarkGray
}

# ============================================================
Section "CPU CACHE (SMBIOS)"
# ============================================================
$cpuCache = Get-CimInstance Win32_CacheMemory
foreach ($cache in $cpuCache) {
    Row $cache.Name ("Size: $($cache.InstalledSize) KB  |  Level: $($cache.Level)  |  Speed: $($cache.Speed) ns  |  Associativity: $($cache.Associativity)  |  Write Policy: $($cache.WritePolicy)")
}

# ============================================================
Section "POWER MANAGEMENT"
# ============================================================
$powerPlan = powercfg /getactivescheme
Row "Active Power Plan"    ($powerPlan -join " ")

Write-Host ""
Write-Host "  Sleep States Available:" -ForegroundColor Green
$sleepStates = powercfg /a
Write-Host ($sleepStates | Out-String)

# ============================================================
Section "ENVIRONMENT"
# ============================================================
Row "PROCESSOR_ARCHITECTURE"   $env:PROCESSOR_ARCHITECTURE
Row "PROCESSOR_IDENTIFIER"     $env:PROCESSOR_IDENTIFIER
Row "PROCESSOR_LEVEL"          $env:PROCESSOR_LEVEL
Row "PROCESSOR_REVISION"       $env:PROCESSOR_REVISION
Row "NUMBER_OF_PROCESSORS"     $env:NUMBER_OF_PROCESSORS
Row "COMPUTERNAME"             $env:COMPUTERNAME
Row "USERNAME"                 $env:USERNAME
Row "USERPROFILE"              $env:USERPROFILE
Row "SystemRoot"               $env:SystemRoot
Row "ProgramFiles"             $env:ProgramFiles

# ============================================================
Section "PERFORMANCE COUNTERS SNAPSHOT"
# ============================================================
try {
    $counters = @(
        "\Memory\Available MBytes",
        "\Memory\Pages/sec",
        "\Memory\Page Faults/sec",
        "\Processor(_Total)\% Processor Time",
        "\Processor(_Total)\% Privileged Time",
        "\Processor(_Total)\% User Time",
        "\Processor(_Total)\% Idle Time",
        "\System\Processor Queue Length",
        "\System\Threads",
        "\System\Processes",
        "\PhysicalDisk(_Total)\Avg. Disk Queue Length",
        "\PhysicalDisk(_Total)\Disk Reads/sec",
        "\PhysicalDisk(_Total)\Disk Writes/sec"
    )
    $samples = Get-Counter $counters -SampleInterval 1 -MaxSamples 1
    foreach ($s in $samples.CounterSamples) {
        $label = ($s.Path -split '\\')[-1]
        Row $label ("{0:N2}" -f $s.CookedValue)
    }
} catch { Row "Performance Counters" "Unavailable" }

# ============================================================
Section "DIRECTX / DISPLAY DETAILS (dxdiag)"
# ============================================================
try {
    $dxDiagOut = "$env:TEMP\dxdiag_out.txt"
    Start-Process -FilePath "dxdiag.exe" -ArgumentList "/t `"$dxDiagOut`"" -Wait -WindowStyle Hidden
    Start-Sleep -Seconds 5
    if (Test-Path $dxDiagOut) {
        $dxContent = Get-Content $dxDiagOut
        $keyLines = $dxContent | Where-Object {
            $_ -match "(DirectX Version|DDI Version|Driver Model|Feature Levels|Dedicated Memory|Shared Memory|Display Memory|Current Mode|Monitor Name|Monitor Model|Video Driver|Driver Version|Driver Date|WDDM|Operating System|System Manufacturer|System Model|BIOS|Processor|Memory|Page file|DirectDraw|Direct3D|AGP Texture)" -and
            $_ -notmatch "^\s*$"
        }
        $keyLines | ForEach-Object { Write-Host ("    " + $_.Trim()) }
        Remove-Item $dxDiagOut -ErrorAction SilentlyContinue
    }
} catch { Row "DxDiag" "Unavailable" }

# ============================================================
Section "WINDOWS UPDATE HISTORY (Last 20)"
# ============================================================
try {
    $wu = Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 20
    foreach ($h in $wu) {
        Row "$($h.HotFixID)" "Type: $($h.Description)  |  Installed: $($h.InstalledOn)  |  By: $($h.InstalledBy)"
    }
} catch { Row "Windows Update" "Unavailable" }

# ============================================================
Section "INSTALLED SOFTWARE (Last 30 installed)"
# ============================================================
$regPaths = @(
    "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
)
$apps = $regPaths | ForEach-Object {
    Get-ItemProperty $_ -ErrorAction SilentlyContinue
} | Where-Object { $_.DisplayName } |
    Select-Object DisplayName, DisplayVersion, Publisher, InstallDate |
    Sort-Object InstallDate -Descending |
    Select-Object -First 30

foreach ($app in $apps) {
    Row "$($app.DisplayName)" "v$($app.DisplayVersion)  |  $($app.Publisher)  |  Installed: $($app.InstallDate)"
}

# ============================================================
Section "DEVICE MANAGER - ALL DEVICES"
# ============================================================
$allDevices = Get-PnpDevice | Sort-Object Class, FriendlyName
$classes = $allDevices | Select-Object -ExpandProperty Class -Unique | Sort-Object
foreach ($class in $classes) {
    $classDevices = $allDevices | Where-Object { $_.Class -eq $class }
    Write-Host ""
    Write-Host ("  [{0}] ({1} devices)" -f $class, $classDevices.Count) -ForegroundColor Green
    foreach ($dev in $classDevices) {
        $color = if ($dev.Status -eq "OK") { "White" } elseif ($dev.Status -eq "Error") { "Red" } else { "Yellow" }
        $icon  = if ($dev.Status -eq "OK") { "+" } elseif ($dev.Status -eq "Unknown") { "?" } else { "!" }
        Write-Host ("    [{0}] {1}" -f $icon, $dev.FriendlyName) -ForegroundColor $color
    }
}

# ============================================================
Section "SUMMARY"
# ============================================================
Write-Host ""
Write-Host "  Collection complete at $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Green
Write-Host $Divider -ForegroundColor Cyan
