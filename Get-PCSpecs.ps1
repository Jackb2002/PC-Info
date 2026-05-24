# Get-PCSpecs.ps1 — PC hardware and system information collector
# Outputs: PC-Specs-<timestamp>.json in the current directory

Set-StrictMode -Off
$ErrorActionPreference = 'Continue'

# ── Helpers ──────────────────────────────────────────────────────────────────

function Safe-Collect([string]$section, [scriptblock]$block) {
    try { & $block }
    catch { @{ error = "$section failed: $($_.Exception.Message)" } }
}

function BytesToGB($bytes) {
    if ($null -eq $bytes -or $bytes -eq 0) { return $null }
    [math]::Round($bytes / 1GB, 2)
}

# ── Collectors (stubs — filled in later tasks) ────────────────────────────────

function Collect-OS {
    Safe-Collect 'OS' {
        $os = Get-CimInstance Win32_OperatingSystem
        [ordered]@{
            Caption        = $os.Caption
            Version        = $os.Version
            BuildNumber    = $os.BuildNumber
            Architecture   = $os.OSArchitecture
            InstallDate    = if ($os.InstallDate)    { $os.InstallDate.ToString('yyyy-MM-dd HH:mm:ss') }    else { $null }
            LastBoot       = if ($os.LastBootUpTime) { $os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm:ss') } else { $null }
            Uptime         = if ($os.LastBootUpTime) {
                                 $ts = (Get-Date).ToUniversalTime() - $os.LastBootUpTime.ToUniversalTime()
                                 '{0}d {1:hh\:mm\:ss}' -f [int]$ts.TotalDays, $ts
                             } else { $null }
            RegisteredUser = $os.RegisteredUser
            SystemDrive    = $os.SystemDrive
            WindowsDir     = $os.WindowsDirectory
            SystemDir      = $os.SystemDirectory
            SerialNumber   = $os.SerialNumber
            Locale         = $os.Locale
            MUILanguages   = $os.MUILanguages
            TotalVirtualMemoryGB = [math]::Round($os.TotalVirtualMemorySize / 1MB, 2)
        }
    }
}

function Collect-System {
    Safe-Collect 'System' {
        $cs = Get-CimInstance Win32_ComputerSystem
        [ordered]@{
            Name               = $cs.Name
            Domain             = $cs.Domain
            Manufacturer       = $cs.Manufacturer
            Model              = $cs.Model
            SystemType         = $cs.SystemType
            TotalRAMBytes      = $cs.TotalPhysicalMemory
            TotalRAMGB         = (BytesToGB $cs.TotalPhysicalMemory)
            NumberOfProcessors = $cs.NumberOfProcessors
            LogicalProcessors  = $cs.NumberOfLogicalProcessors
            HypervisorPresent  = $cs.HypervisorPresent
            PCSystemType       = $cs.PCSystemType
            PowerState         = $cs.PowerState
        }
    }
}

function Collect-BIOS {
    Safe-Collect 'BIOS' {
        $b = Get-CimInstance Win32_BIOS
        $sb = $null
        try { $sb = Confirm-SecureBootUEFI } catch {}
        [ordered]@{
            Manufacturer      = $b.Manufacturer
            Name              = $b.Name
            Version           = (($b.BIOSVersion) -join ', ')
            SMBIOSVersion     = $b.SMBIOSBIOSVersion
            SMBIOSMajor       = $b.SMBIOSMajorVersion
            SMBIOSMinor       = $b.SMBIOSMinorVersion
            ReleaseDate       = if ($b.ReleaseDate) { $b.ReleaseDate.ToString('yyyy-MM-dd') } else { $null }
            SerialNumber      = $b.SerialNumber
            PrimaryBIOS       = $b.PrimaryBIOS
            SecureBoot        = $sb
        }
    }
}

function Collect-Motherboard {
    Safe-Collect 'Motherboard' {
        $m = Get-CimInstance Win32_BaseBoard
        [ordered]@{
            Manufacturer = $m.Manufacturer
            Product      = $m.Product
            Version      = $m.Version
            SerialNumber = $m.SerialNumber
            HostingBoard = $m.HostingBoard
            Status       = $m.Status
        }
    }
}
function Collect-CPU {
    Safe-Collect 'CPU' {
        $cpus = Get-CimInstance Win32_Processor
        $regPath = 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0'
        $reg = Get-ItemProperty $regPath -ErrorAction SilentlyContinue

        $archMap = @{0='x86';1='MIPS';2='Alpha';3='PowerPC';5='ARM';6='Itanium';9='x64'}

        $coreLoad = @()
        try {
            $samples = Get-Counter '\Processor(*)\% Processor Time' -SampleInterval 1 -MaxSamples 2 -ErrorAction Stop
            $coreLoad = $samples.CounterSamples |
                Where-Object { $_.InstanceName -ne '_total' } |
                Sort-Object { [int]$_.InstanceName } |
                ForEach-Object { [ordered]@{ Core = $_.InstanceName; LoadPct = [math]::Round($_.CookedValue,1) } }
        } catch {}

        $list = foreach ($cpu in $cpus) {
            [ordered]@{
                DeviceID         = $cpu.DeviceID
                Name             = if ($cpu.Name) { $cpu.Name.Trim() } else { $null }
                Manufacturer     = $cpu.Manufacturer
                Caption          = $cpu.Caption
                Architecture     = if ($archMap.ContainsKey([int]$cpu.Architecture)) { $archMap[[int]$cpu.Architecture] } else { "$($cpu.Architecture)" }
                Socket           = $cpu.SocketDesignation
                Cores            = $cpu.NumberOfCores
                EnabledCores     = $cpu.NumberOfEnabledCore
                LogicalProcessors= $cpu.NumberOfLogicalProcessors
                ThreadsPerCore   = if ($cpu.NumberOfCores) { [math]::Round($cpu.NumberOfLogicalProcessors / $cpu.NumberOfCores, 0) } else { $null }
                MaxClockMHz      = $cpu.MaxClockSpeed
                CurrentClockMHz  = $cpu.CurrentClockSpeed
                ExternalClockMHz = $cpu.ExtClockSpeed
                L2CacheKB        = $cpu.L2CacheSize
                L3CacheKB        = $cpu.L3CacheSize
                CurrentVoltage   = if ($null -ne $cpu.CurrentVoltage) { $cpu.CurrentVoltage / 10.0 } else { $null }
                LoadPct          = $cpu.LoadPercentage
                ProcessorId      = $cpu.ProcessorId
                Status           = $cpu.Status
            }
        }

        [ordered]@{
            Processors   = @($list)
            CoreLoad     = @($coreLoad)
            Registry     = if ($reg) { [ordered]@{
                MHz              = $reg.'~MHz'
                VendorIdentifier = $reg.VendorIdentifier
                Identifier       = $reg.Identifier
                ProcessorName    = $reg.ProcessorNameString
                FeatureSet       = '0x{0:X8}' -f $reg.FeatureSet
            }} else { $null }
        }
    }
}

function Collect-Memory {
    Safe-Collect 'Memory' {
        $cs  = Get-CimInstance Win32_ComputerSystem
        $wos = Get-CimInstance Win32_OperatingSystem
        $totalBytes = $cs.TotalPhysicalMemory
        $freeBytes  = $wos.FreePhysicalMemory * 1KB

        $memTypeMap = @{15='SDRAM';18='DDR';19='DDR2';20='DDR2 FB-DIMM';24='DDR3';26='DDR4';34='DDR5'}
        $ffMap      = @{8='DIMM';9='Proprietary';12='SO-DIMM';13='TSOP'}

        $dimms = Get-CimInstance Win32_PhysicalMemory | ForEach-Object {
            [ordered]@{
                BankLabel       = $_.BankLabel
                DeviceLocator   = $_.DeviceLocator
                CapacityGB      = (BytesToGB $_.Capacity)
                SpeedMHz        = $_.Speed
                ConfigSpeedMHz  = $_.ConfiguredClockSpeed
                MemoryType      = if ($memTypeMap.ContainsKey([int]$_.SMBIOSMemoryType)) { $memTypeMap[[int]$_.SMBIOSMemoryType] } else { "Type $($_.SMBIOSMemoryType)" }
                FormFactor      = if ($ffMap.ContainsKey([int]$_.FormFactor)) { $ffMap[[int]$_.FormFactor] } else { "$($_.FormFactor)" }
                Manufacturer    = $_.Manufacturer
                PartNumber      = if ($_.PartNumber) { $_.PartNumber.Trim() } else { $null }
                SerialNumber    = $_.SerialNumber
                DataWidthBit    = $_.DataWidth
                TotalWidthBit   = $_.TotalWidth
                ConfigVoltage_mV= $_.ConfiguredVoltage
                MinVoltage_mV   = $_.MinVoltage
                MaxVoltage_mV   = $_.MaxVoltage
            }
        }

        $eccMap = @{3='None';4='Parity';5='Single-bit ECC';6='Multi-bit ECC';7='CRC'}
        $arrayList = @(Get-CimInstance Win32_PhysicalMemoryArray | ForEach-Object {
            [ordered]@{
                Tag           = $_.Tag
                MaxCapacityGB = [math]::Round($_.MaxCapacity * 1KB / 1GB, 0)
                TotalSlots    = $_.MemoryDevices
                ECCType       = if ($eccMap.ContainsKey([int]$_.MemoryErrorCorrection)) { $eccMap[[int]$_.MemoryErrorCorrection] } else { "$($_.MemoryErrorCorrection)" }
            }
        })

        $pf = Get-CimInstance Win32_PageFileUsage
        $pageFiles = $pf | ForEach-Object {
            [ordered]@{ Path = $_.Name; AllocatedMB = $_.AllocatedBaseSize; UsedMB = $_.CurrentUsage; PeakMB = $_.PeakUsage }
        }

        [ordered]@{
            TotalGB         = (BytesToGB $totalBytes)
            AvailableGB     = (BytesToGB $freeBytes)
            InUseGB         = if ($totalBytes -and $freeBytes) { [math]::Round((BytesToGB $totalBytes) - (BytesToGB $freeBytes), 2) } else { $null }
            DIMMs           = @($dimms)
            Arrays          = $arrayList
            PageFiles       = @($pageFiles)
        }
    }
}
function Collect-GPU           { Safe-Collect 'GPU'         { @{} } }
function Collect-Storage       { Safe-Collect 'Storage'     { @{} } }
function Collect-Network       { Safe-Collect 'Network'     { @{} } }
function Collect-Audio         { Safe-Collect 'Audio'       { @{} } }
function Collect-Input         { Safe-Collect 'Input'       { @{} } }
function Collect-Chassis       { Safe-Collect 'Chassis'     { @{} } }
function Collect-Battery       { Safe-Collect 'Battery'     { @{} } }
function Collect-CPUCache      { Safe-Collect 'CPUCache'    { @{} } }
function Collect-SystemState   { Safe-Collect 'SystemState' { @{} } }
function Collect-Security      { Safe-Collect 'Security'    { @{} } }
function Collect-DevEnv        { Safe-Collect 'DevEnv'      { @{} } }
function Collect-Updates       { Safe-Collect 'Updates'     { @{} } }
function Collect-Software      { Safe-Collect 'Software'    { @{} } }
function Collect-Devices       { Safe-Collect 'Devices'     { @{} } }
function Collect-Performance   { Safe-Collect 'Performance' { @{} } }

# ── Main ─────────────────────────────────────────────────────────────────────

$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { $PWD.Path }
$outFile   = Join-Path $scriptDir "PC-Specs-$timestamp.json"

Write-Host "Collecting system information..." -ForegroundColor Cyan

$data = [ordered]@{
    CollectedAt  = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    OS           = Collect-OS
    System       = Collect-System
    BIOS         = Collect-BIOS
    Motherboard  = Collect-Motherboard
    CPU          = Collect-CPU
    Memory       = Collect-Memory
    GPU          = Collect-GPU
    Storage      = Collect-Storage
    Network      = Collect-Network
    Audio        = Collect-Audio
    Input        = Collect-Input
    Chassis      = Collect-Chassis
    Battery      = Collect-Battery
    CPUCache     = Collect-CPUCache
    SystemState  = Collect-SystemState
    Security     = Collect-Security
    DevEnv       = Collect-DevEnv
    Updates      = Collect-Updates
    Software     = Collect-Software
    Devices      = Collect-Devices
    Performance  = Collect-Performance
}

$data | ConvertTo-Json -Depth 15 | Out-File -FilePath $outFile -Encoding UTF8
Write-Host "Saved: $outFile" -ForegroundColor Green
