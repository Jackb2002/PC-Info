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
function Collect-GPU {
    Safe-Collect 'GPU' {
        $gpus = Get-CimInstance Win32_VideoController
        $monitors = Get-CimInstance Win32_DesktopMonitor

        $gpuList = $gpus | ForEach-Object {
            $driverDate = $null
            try { if ($_.DriverDate) { $driverDate = $_.DriverDate.ToString('yyyy-MM-dd') } } catch {}
            [ordered]@{
                Name            = $_.Name
                PNPDeviceID     = $_.PNPDeviceID
                AdapterRAMGB    = (BytesToGB $_.AdapterRAM)
                AdapterDACType  = $_.AdapterDACType
                VideoProcessor  = $_.VideoProcessor
                DriverVersion   = $_.DriverVersion
                DriverDate      = $driverDate
                ResolutionW     = $_.CurrentHorizontalResolution
                ResolutionH     = $_.CurrentVerticalResolution
                RefreshRateHz   = $_.CurrentRefreshRate
                MaxRefreshHz    = $_.MaxRefreshRate
                BitsPerPixel    = $_.CurrentBitsPerPixel
                Status          = $_.Status
            }
        }

        $dxDiagData = @{}
        try {
            $tmp = "$env:TEMP\dxdiag_$( Get-Date -Format 'HHmmss').txt"
            Start-Process dxdiag.exe -ArgumentList "/t `"$tmp`"" -Wait -WindowStyle Hidden
            Start-Sleep 5
            if (Test-Path $tmp) {
                $lines = Get-Content $tmp
                foreach ($line in $lines) {
                    if ($line -match '^\s*(DirectX Version|DDI Version|Driver Model|Feature Levels|Dedicated Memory|Shared Memory|Display Memory)\s*:\s*(.+)$') {
                        $dxDiagData[$Matches[1].Trim()] = $Matches[2].Trim()
                    }
                }
                Remove-Item $tmp -ErrorAction SilentlyContinue
            }
        } catch {}

        $monList = $monitors | ForEach-Object {
            [ordered]@{
                Name        = $_.Name
                PNPDeviceID = $_.PNPDeviceID
                WidthPx     = $_.ScreenWidth
                HeightPx    = $_.ScreenHeight
                PpiX        = $_.PixelsPerXLogicalInch
                PpiY        = $_.PixelsPerYLogicalInch
                Type        = $_.MonitorType
                Status      = $_.Status
            }
        }

        [ordered]@{
            GPUs     = @($gpuList)
            Monitors = @($monList)
            DxDiag   = $dxDiagData
        }
    }
}

function Collect-Storage {
    Safe-Collect 'Storage' {
        $disks = Get-CimInstance Win32_DiskDrive | ForEach-Object {
            [ordered]@{
                Index         = $_.Index
                Model         = $_.Model
                Manufacturer  = $_.Manufacturer
                SerialNumber  = if ($_.SerialNumber) { $_.SerialNumber.Trim() } else { $null }
                Interface     = $_.InterfaceType
                MediaType     = $_.MediaType
                Firmware      = if ($_.FirmwareRevision) { $_.FirmwareRevision.Trim() } else { $null }
                SizeGB        = (BytesToGB $_.Size)
                Partitions    = $_.Partitions
                BytesPerSector= $_.BytesPerSector
                TotalSectors  = $_.TotalSectors
                Status        = $_.Status
                PNPDeviceID   = $_.PNPDeviceID
            }
        }

        $dtMap = @{0='Unknown';1='No Root Dir';2='Removable';3='Local';4='Network';5='CD-ROM';6='RAM'}
        $volumes = Get-CimInstance Win32_LogicalDisk | Where-Object { $_.DriveType -ne 5 } | ForEach-Object {
            [ordered]@{
                DeviceID      = $_.DeviceID
                VolumeName    = $_.VolumeName
                DriveType     = if ($dtMap.ContainsKey([int]$_.DriveType)) { $dtMap[[int]$_.DriveType] } else { "$($_.DriveType)" }
                FileSystem    = $_.FileSystem
                SizeGB        = (BytesToGB $_.Size)
                FreeGB        = (BytesToGB $_.FreeSpace)
                UsedGB        = if ($_.Size) { [math]::Round(($_.Size - $_.FreeSpace) / 1GB, 2) } else { 0 }
                FreePct       = if ($_.Size) { [math]::Round($_.FreeSpace / $_.Size * 100, 1) } else { 0 }
                VolumeSerial  = $_.VolumeSerialNumber
            }
        }

        $partitions = Get-CimInstance Win32_DiskPartition | ForEach-Object {
            [ordered]@{
                Name        = $_.Name
                Type        = $_.Type
                SizeGB      = (BytesToGB $_.Size)
                Bootable    = $_.Bootable
                Boot        = $_.BootPartition
                Primary     = $_.PrimaryPartition
            }
        }

        $physHealth = @()
        try {
            $physHealth = Get-PhysicalDisk | ForEach-Object {
                $rel = @{}
                try {
                    $r = $_ | Get-StorageReliabilityCounter -ErrorAction Stop
                    $rel = [ordered]@{
                        TempC           = $r.Temperature
                        WearPct         = $r.Wear
                        PowerOnHours    = $r.PowerOnHours
                        ReadErrorsTotal = $r.ReadErrorsTotal
                        WriteErrorsTotal= $r.WriteErrorsTotal
                        ReadLatencyMaxMs= $r.ReadLatencyMax
                        WriteLatencyMaxMs=$r.WriteLatencyMax
                    }
                } catch {}
                [ordered]@{
                    DeviceId          = $_.DeviceId
                    FriendlyName      = $_.FriendlyName
                    MediaType         = $_.MediaType
                    BusType           = $_.BusType
                    HealthStatus      = $_.HealthStatus
                    OperationalStatus = ($_.OperationalStatus -join ', ')
                    SizeGB            = (BytesToGB $_.Size)
                    Firmware          = $_.FirmwareVersion
                    Model             = $_.Model
                    SerialNumber      = $_.SerialNumber
                    Reliability       = $rel
                }
            }
        } catch {}

        [ordered]@{
            PhysicalDisks = @($disks)
            LogicalDrives = @($volumes)
            Partitions    = @($partitions)
            Health        = @($physHealth)
        }
    }
}
function Collect-Network {
    Safe-Collect 'Network' {
        $allNics = Get-CimInstance Win32_NetworkAdapter | Sort-Object NetConnectionID
        $ipNics  = Get-CimInstance Win32_NetworkAdapterConfiguration | Where-Object { $_.IPEnabled }

        $adapterList = $allNics | ForEach-Object {
            $speedMbps = if ($_.Speed) { [math]::Round($_.Speed / 1MB, 0) } else { $null }
            [ordered]@{
                Name            = $_.Name
                MAC             = $_.MACAddress
                SpeedMbps       = $speedMbps
                Enabled         = $_.NetEnabled
                ConnectionID    = $_.NetConnectionID
                AdapterType     = $_.AdapterType
                Manufacturer    = $_.Manufacturer
                PNPDeviceID     = $_.PNPDeviceID
            }
        }

        $activeAdapters = $ipNics | ForEach-Object {
            [ordered]@{
                Index           = $_.Index
                Description     = $_.Description
                MAC             = $_.MACAddress
                IPAddresses     = $_.IPAddress
                Subnets         = $_.IPSubnet
                DefaultGateway  = $_.DefaultIPGateway
                DNSServers      = $_.DNSServerSearchOrder
                DNSDomain       = $_.DNSDomain
                DHCPEnabled     = $_.DHCPEnabled
                DHCPServer      = $_.DHCPServer
                MTU             = $_.MTU
            }
        }

        $tcpConns = @()
        try {
            $tcpConns = Get-NetTCPConnection -ErrorAction Stop | ForEach-Object {
                $procName = try { (Get-Process -Id $_.OwningProcess -ErrorAction Stop).Name } catch { "PID $($_.OwningProcess)" }
                [ordered]@{
                    LocalAddress  = $_.LocalAddress
                    LocalPort     = $_.LocalPort
                    RemoteAddress = $_.RemoteAddress
                    RemotePort    = $_.RemotePort
                    State         = $_.State.ToString()
                    Process       = $procName
                    PID           = $_.OwningProcess
                }
            }
        } catch {}

        $listeningPorts = @()
        try {
            $tcpListening = Get-NetTCPConnection -State Listen -ErrorAction Stop | ForEach-Object {
                $procName = try { (Get-Process -Id $_.OwningProcess -ErrorAction Stop).Name } catch { "PID $($_.OwningProcess)" }
                [ordered]@{ Port = $_.LocalPort; Address = $_.LocalAddress; Process = $procName; PID = $_.OwningProcess; Protocol = 'TCP' }
            } | Sort-Object Port
            $udpPorts = Get-NetUDPEndpoint -ErrorAction Stop | ForEach-Object {
                $procName = try { (Get-Process -Id $_.OwningProcess -ErrorAction Stop).Name } catch { "PID $($_.OwningProcess)" }
                [ordered]@{ Port = $_.LocalPort; Address = $_.LocalAddress; Process = $procName; PID = $_.OwningProcess; Protocol = 'UDP' }
            } | Sort-Object Port
            $listeningPorts = @($tcpListening) + @($udpPorts)
        } catch {}

        $routes = @()
        try {
            $routes = Get-NetRoute -ErrorAction Stop | ForEach-Object {
                [ordered]@{
                    Destination   = $_.DestinationPrefix
                    NextHop       = $_.NextHop
                    InterfaceAlias= $_.InterfaceAlias
                    Metric        = $_.RouteMetric
                    Protocol      = $_.Protocol.ToString()
                }
            }
        } catch {}

        $arp = @()
        try {
            $arp = Get-NetNeighbor -ErrorAction Stop | Where-Object { $_.LinkLayerAddress -ne '00-00-00-00-00-00' } | ForEach-Object {
                [ordered]@{
                    IPAddress    = $_.IPAddress
                    MAC          = $_.LinkLayerAddress
                    State        = $_.State.ToString()
                    Interface    = $_.InterfaceAlias
                }
            }
        } catch {}

        $dnsCache = @()
        try {
            $dnsCache = Get-DnsClientCache -ErrorAction Stop | Select-Object -First 50 | ForEach-Object {
                [ordered]@{ Entry = $_.Entry; Name = $_.Name; Type = $_.Type; TTL = $_.TimeToLive; Data = $_.Data }
            }
        } catch {}

        $dnsConfig = @()
        try {
            $dnsConfig = Get-DnsClient -ErrorAction Stop | ForEach-Object {
                [ordered]@{
                    Interface        = $_.InterfaceAlias
                    ConnectionSpecificSuffix = $_.ConnectionSpecificSuffix
                    SearchSuffixes   = $_.SearchSuffixes
                    RegisterThisConnectionsAddress = $_.RegisterThisConnectionsAddress
                }
            }
        } catch {}

        [ordered]@{
            AllAdapters    = @($adapterList)
            ActiveAdapters = @($activeAdapters)
            TCPConnections = @($tcpConns)
            ListeningPorts = @($listeningPorts)
            RoutingTable   = @($routes)
            ARPNeighbours  = @($arp)
            DNSCache       = @($dnsCache)
            DNSConfig      = @($dnsConfig)
        }
    }
}
function Collect-Audio {
    Safe-Collect 'Audio' {
        @(Get-CimInstance Win32_SoundDevice | ForEach-Object {
            [ordered]@{ Name = $_.Name; Manufacturer = $_.Manufacturer; Status = $_.Status; PNPDeviceID = $_.PNPDeviceID }
        })
    }
}

function Collect-Input {
    Safe-Collect 'Input' {
        $keyboards = @(Get-CimInstance Win32_Keyboard | ForEach-Object {
            [ordered]@{ Name = $_.Name; Layout = $_.Layout; FunctionKeys = $_.NumberOfFunctionKeys }
        })
        $pointing = @(Get-CimInstance Win32_PointingDevice | ForEach-Object {
            [ordered]@{ Name = $_.Name; Manufacturer = $_.Manufacturer; Buttons = $_.NumberOfButtons; HardwareType = $_.HardwareType; PNPDeviceID = $_.PNPDeviceID }
        })
        [ordered]@{ Keyboards = $keyboards; PointingDevices = $pointing }
    }
}

function Collect-Chassis {
    Safe-Collect 'Chassis' {
        $c = Get-CimInstance Win32_SystemEnclosure
        [ordered]@{
            Manufacturer   = $c.Manufacturer
            Model          = $c.Model
            SerialNumber   = $c.SerialNumber
            SMBIOSAssetTag = $c.SMBIOSAssetTag
            ChassisTypes   = $c.ChassisTypes
            LockPresent    = $c.LockPresent
        }
    }
}

function Collect-Battery {
    Safe-Collect 'Battery' {
        $bats = @(Get-CimInstance Win32_Battery)
        if (-not $bats) { return @{ Present = $false } }
        $chemMap = @{3='Lead Acid';4='Nickel Cadmium';5='Nickel Metal Hydride';6='Lithium-ion';7='Zinc air';8='Lithium Polymer'}
        @($bats | ForEach-Object {
            [ordered]@{
                Present                = $true
                Name                   = $_.Name
                Chemistry              = if ($chemMap.ContainsKey([int]$_.Chemistry)) { $chemMap[[int]$_.Chemistry] } else { "$($_.Chemistry)" }
                DesignCapacity_mWh     = $_.DesignCapacity
                FullChargeCapacity_mWh = $_.FullChargeCapacity
                ChargeRemainingPct     = $_.EstimatedChargeRemaining
                EstimatedRunTime_min   = $_.EstimatedRunTime
                DesignVoltage_mV       = $_.DesignVoltage
                Status                 = $_.BatteryStatus
            }
        })
    }
}

function Collect-CPUCache {
    Safe-Collect 'CPUCache' {
        @(Get-CimInstance Win32_CacheMemory | ForEach-Object {
            [ordered]@{ Name = $_.Name; InstalledSizeKB = $_.InstalledSize; Level = $_.Level; Associativity = $_.Associativity; WritePolicy = $_.WritePolicy; SpeedNs = $_.Speed }
        })
    }
}
function Collect-SystemState {
    Safe-Collect 'SystemState' {
        $services = @(Get-Service | ForEach-Object {
            [ordered]@{ Name = $_.Name; DisplayName = $_.DisplayName; Status = $_.Status.ToString(); StartType = $_.StartType.ToString() }
        } | Sort-Object Status, Name)

        $startupWMI = @(Get-CimInstance Win32_StartupCommand | ForEach-Object {
            [ordered]@{ Name = $_.Name; Command = $_.Command; Location = $_.Location; User = $_.User }
        })
        $startupReg = @()
        $regRunPaths = @(
            'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
            'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce'
        )
        foreach ($path in $regRunPaths) {
            try {
                $props = Get-ItemProperty $path -ErrorAction Stop
                $props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object {
                    $startupReg += [ordered]@{ Name = $_.Name; Command = $_.Value; Location = $path }
                }
            } catch {}
        }

        $tasks = @()
        try {
            $tasks = @(Get-ScheduledTask -ErrorAction Stop |
                Where-Object { $_.TaskPath -notlike '\Microsoft\*' } |
                ForEach-Object {
                    $info = $_ | Get-ScheduledTaskInfo -ErrorAction SilentlyContinue
                    $lastRun = $null; $nextRun = $null
                    try { if ($info.LastRunTime)  { $lastRun = $info.LastRunTime.ToString('yyyy-MM-dd HH:mm:ss') } } catch {}
                    try { if ($info.NextRunTime)  { $nextRun = $info.NextRunTime.ToString('yyyy-MM-dd HH:mm:ss') } } catch {}
                    [ordered]@{
                        Name        = $_.TaskName
                        Path        = $_.TaskPath
                        State       = $_.State.ToString()
                        LastRunTime = $lastRun
                        LastResult  = $info.LastTaskResult
                        NextRunTime = $nextRun
                        Triggers    = ($_.Triggers | ForEach-Object { $_.CimClass.CimClassName }) -join ', '
                    }
                })
        } catch {}

        $procs = @()
        try {
            $procs = @(Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 30 | ForEach-Object {
                $startTime = $null
                try { $startTime = $_.StartTime.ToString('yyyy-MM-dd HH:mm:ss') } catch {}
                [ordered]@{
                    Name         = $_.Name
                    PID          = $_.Id
                    WorkingSetMB = [math]::Round($_.WorkingSet64 / 1MB, 1)
                    PrivateMB    = [math]::Round($_.PrivateMemorySize64 / 1MB, 1)
                    CPUTimeSec   = [math]::Round($_.CPU, 1)
                    StartTime    = $startTime
                }
            })
        } catch {}

        $events = @()
        try {
            $since = (Get-Date).AddDays(-7)
            $events = @(Get-WinEvent -FilterHashtable @{
                LogName   = 'System','Application'
                Level     = 1,2,3
                StartTime = $since
            } -MaxEvents 50 -ErrorAction Stop | ForEach-Object {
                [ordered]@{
                    Time    = $_.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss')
                    Log     = $_.LogName
                    Level   = $_.LevelDisplayName
                    Source  = $_.ProviderName
                    EventId = $_.Id
                    Message = $_.Message.Substring(0, [Math]::Min(200, $_.Message.Length))
                }
            })
        } catch {}

        [ordered]@{
            Services       = $services
            StartupWMI     = $startupWMI
            StartupReg     = $startupReg
            ScheduledTasks = $tasks
            TopProcesses   = $procs
            EventLog       = $events
        }
    }
}
function Collect-Security {
    Safe-Collect 'Security' {
        $defender = @{}
        try {
            $mp = Get-MpComputerStatus -ErrorAction Stop
            $avSigDate = $null; $lastFull = $null; $lastQuick = $null
            try { if ($mp.AntivirusSignatureLastUpdated) { $avSigDate = $mp.AntivirusSignatureLastUpdated.ToString('yyyy-MM-dd') } } catch {}
            try { if ($mp.FullScanEndTime)  { $lastFull  = $mp.FullScanEndTime.ToString('yyyy-MM-dd HH:mm:ss') } } catch {}
            try { if ($mp.QuickScanEndTime) { $lastQuick = $mp.QuickScanEndTime.ToString('yyyy-MM-dd HH:mm:ss') } } catch {}
            $defender = [ordered]@{
                RealTimeProtection     = $mp.RealTimeProtectionEnabled
                AntivirusEnabled       = $mp.AntivirusEnabled
                AntispywareEnabled     = $mp.AntispywareEnabled
                AVSignatureVersion     = $mp.AntivirusSignatureVersion
                AVSignatureDate        = $avSigDate
                ASSignatureVersion     = $mp.AntispywareSignatureVersion
                LastFullScan           = $lastFull
                LastQuickScan          = $lastQuick
                AMServiceVersion       = $mp.AMServiceVersion
                AMEngineVersion        = $mp.AMEngineVersion
                TamperProtection       = $mp.IsTamperProtected
            }
        } catch {}

        $fwProfiles = @()
        try {
            $fwProfiles = @(Get-NetFirewallProfile -ErrorAction Stop | ForEach-Object {
                [ordered]@{
                    Profile         = $_.Name
                    Enabled         = $_.Enabled
                    DefaultInbound  = $_.DefaultInboundAction.ToString()
                    DefaultOutbound = $_.DefaultOutboundAction.ToString()
                    LogFileName     = $_.LogFileName
                }
            })
        } catch {}

        $fwRules = @()
        try {
            $fwRules = @(Get-NetFirewallRule -Enabled True -ErrorAction Stop |
                Where-Object { $_.Owner -ne 'Microsoft' -or $_.Group -eq '' } |
                Select-Object -First 200 |
                ForEach-Object {
                    $portFilter = $_ | Get-NetFirewallPortFilter -ErrorAction SilentlyContinue
                    $addrFilter = $_ | Get-NetFirewallAddressFilter -ErrorAction SilentlyContinue
                    [ordered]@{
                        Name          = $_.DisplayName
                        Direction     = $_.Direction.ToString()
                        Action        = $_.Action.ToString()
                        Protocol      = $portFilter.Protocol
                        LocalPort     = $portFilter.LocalPort
                        RemoteAddress = $addrFilter.RemoteAddress
                        Profile       = $_.Profile.ToString()
                        Group         = $_.Group
                    }
                })
        } catch {}

        $bitlocker = @()
        try {
            $bitlocker = @(Get-BitLockerVolume -ErrorAction Stop | ForEach-Object {
                [ordered]@{
                    MountPoint       = $_.MountPoint
                    ProtectionStatus = $_.ProtectionStatus.ToString()
                    EncryptionMethod = $_.EncryptionMethod.ToString()
                    LockStatus       = $_.LockStatus.ToString()
                    VolumeType       = $_.VolumeType.ToString()
                }
            })
        } catch {}

        $localUsers = @()
        try {
            $localUsers = @(Get-LocalUser -ErrorAction Stop | ForEach-Object {
                $lastLogon = $null
                try { if ($_.LastLogon) { $lastLogon = $_.LastLogon.ToString('yyyy-MM-dd HH:mm:ss') } } catch {}
                [ordered]@{
                    Name               = $_.Name
                    Enabled            = $_.Enabled
                    LastLogon          = $lastLogon
                    PasswordRequired   = $_.PasswordRequired
                    PasswordChangeable = $_.UserMayChangePassword
                    NeverExpires       = $_.PasswordNeverExpires
                    Description        = $_.Description
                }
            })
        } catch {}

        $localGroups = @()
        try {
            $localGroups = @(Get-LocalGroup -ErrorAction Stop | ForEach-Object {
                $members = @()
                try { $members = @(Get-LocalGroupMember $_.Name -ErrorAction Stop | Select-Object -ExpandProperty Name) } catch {}
                [ordered]@{ Name = $_.Name; Description = $_.Description; Members = $members }
            })
        } catch {}

        $uacMap = @{0='Never notify';1='Notify app changes (no dim)';2='Notify app changes (dim)';5='Always notify'}
        $uac = @{}
        try {
            $uacReg  = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction Stop
            $consent = [int]$uacReg.ConsentPromptBehaviorAdmin
            $uac = [ordered]@{
                EnableLUA                  = [bool]$uacReg.EnableLUA
                ConsentPromptBehaviorAdmin = $consent
                Description                = if ($uacMap.ContainsKey($consent)) { $uacMap[$consent] } else { "Level $consent" }
                PromptOnSecureDesktop      = [bool]$uacReg.PromptOnSecureDesktop
            }
        } catch {}

        [ordered]@{
            Defender    = $defender
            FWProfiles  = $fwProfiles
            FWRules     = $fwRules
            BitLocker   = $bitlocker
            LocalUsers  = $localUsers
            LocalGroups = $localGroups
            UAC         = $uac
        }
    }
}
function Collect-DevEnv {
    Safe-Collect 'DevEnv' {
        function TryCmd([string]$cmd, [string]$args) {
            try {
                $out = & $cmd $args.Split(' ') 2>&1
                if ($LASTEXITCODE -eq 0 -or $out) { ($out | Out-String).Trim() } else { $null }
            } catch { $null }
        }
        function HasCmd([string]$cmd) { $null -ne (Get-Command $cmd -ErrorAction SilentlyContinue) }

        $dotnetSdks = @(); $dotnetRuntimes = @()
        if (HasCmd 'dotnet') {
            try { $dotnetSdks     = @(dotnet --list-sdks     2>&1 | Where-Object { $_ -match '\d' }) } catch {}
            try { $dotnetRuntimes = @(dotnet --list-runtimes 2>&1 | Where-Object { $_ -match '\d' }) } catch {}
        }

        $node   = if (HasCmd 'node')   { TryCmd 'node'   '--version' }  else { $null }
        $npm    = if (HasCmd 'npm')    { TryCmd 'npm'    '--version' }  else { $null }
        $npmGlobals = @()
        if (HasCmd 'npm') {
            try { $npmGlobals = @(npm list -g --depth 0 2>&1 | Where-Object { $_ -match '^\S' -and $_ -notmatch '^/' }) } catch {}
        }

        $python  = if (HasCmd 'python') { TryCmd 'python' '--version' } else { $null }
        $pip     = if (HasCmd 'pip')    { TryCmd 'pip'    '--version' } else { $null }
        $pipPkgs = @()
        if (HasCmd 'pip') {
            try { $pipPkgs = @(pip list --format=columns 2>&1 | Select-Object -Skip 2) } catch {}
        }

        $java  = if (HasCmd 'java')  { TryCmd 'java'  '-version' } else { $null }
        $go    = if (HasCmd 'go')    { TryCmd 'go'    'version'  } else { $null }
        $rustc = if (HasCmd 'rustc') { TryCmd 'rustc' '--version'} else { $null }
        $cargo = if (HasCmd 'cargo') { TryCmd 'cargo' '--version'} else { $null }

        $gitConfig = @{}
        if (HasCmd 'git') {
            try {
                git config --global --list 2>&1 | ForEach-Object {
                    if ($_ -match '^(.+?)=(.*)$') { $gitConfig[$Matches[1]] = $Matches[2] }
                }
            } catch {}
        }

        $vscodeExts = @()
        if (HasCmd 'code') {
            try { $vscodeExts = @(code --list-extensions 2>&1) } catch {}
        }

        $vsInstalls = @()
        $vsRegPaths = @(
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\SxS\VS7',
            'HKLM:\SOFTWARE\Microsoft\VisualStudio\SxS\VS7'
        )
        foreach ($p in $vsRegPaths) {
            try {
                $props = Get-ItemProperty $p -ErrorAction Stop
                $props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object {
                    $vsInstalls += [ordered]@{ Version = $_.Name; InstallPath = $_.Value }
                }
            } catch {}
        }

        $wsl = @()
        if (HasCmd 'wsl') {
            try {
                $wslOut = wsl --list --verbose 2>&1
                $wsl = @($wslOut | Where-Object { $_ -match '\S' } | ForEach-Object { $_.Trim() })
            } catch {}
        }

        $sensitiveKeys = 'KEY','SECRET','TOKEN','PASSWORD','PASS','CREDENTIAL','APIKEY','API_KEY'
        $envVars = [ordered]@{}
        [System.Environment]::GetEnvironmentVariables() | ForEach-Object {
            $_.GetEnumerator() | Sort-Object Name | ForEach-Object {
                $isSensitive = $sensitiveKeys | Where-Object { $_.Name -like "*$_*" }
                if (-not $isSensitive) { $envVars[$_.Name] = $_.Value }
            }
        }

        $pathEntries = $env:PATH -split ';' | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
        $dups = $pathEntries | Group-Object | Where-Object { $_.Count -gt 1 } | Select-Object -ExpandProperty Name

        [ordered]@{
            DotNetSDKs       = $dotnetSdks
            DotNetRuntimes   = $dotnetRuntimes
            NodeVersion      = $node
            NpmVersion       = $npm
            NpmGlobalPkgs    = $npmGlobals
            PythonVersion    = $python
            PipVersion       = $pip
            PipPackages      = $pipPkgs
            JavaVersion      = $java
            GoVersion        = $go
            RustcVersion     = $rustc
            CargoVersion     = $cargo
            GitConfig        = $gitConfig
            VSCodeExtensions = $vscodeExts
            VisualStudio     = $vsInstalls
            WSL              = $wsl
            PathEntries      = $pathEntries
            PathDuplicates   = $dups
            EnvVars          = $envVars
        }
    }
}
function Collect-Updates {
    Safe-Collect 'Updates' {
        @(Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 20 | ForEach-Object {
            $installedOn = $null
            try { if ($_.InstalledOn) { $installedOn = $_.InstalledOn.ToString('yyyy-MM-dd') } } catch {}
            [ordered]@{ HotFixID = $_.HotFixID; Description = $_.Description; InstalledOn = $installedOn; InstalledBy = $_.InstalledBy }
        })
    }
}

function Collect-Software {
    Safe-Collect 'Software' {
        $regPaths = @(
            'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
        )
        @($regPaths | ForEach-Object {
            Get-ItemProperty $_ -ErrorAction SilentlyContinue
        } | Where-Object { $_.DisplayName } |
        Sort-Object InstallDate -Descending |
        ForEach-Object {
            [ordered]@{ Name = $_.DisplayName; Version = $_.DisplayVersion; Publisher = $_.Publisher; InstallDate = $_.InstallDate }
        })
    }
}

function Collect-Devices {
    Safe-Collect 'Devices' {
        $all = Get-PnpDevice | Sort-Object Class, FriendlyName
        $grouped = $all | Group-Object Class | Sort-Object Name | ForEach-Object {
            [ordered]@{
                Class   = $_.Name
                Count   = $_.Count
                Devices = @($_.Group | ForEach-Object {
                    [ordered]@{ Name = $_.FriendlyName; Status = $_.Status.ToString(); InstanceId = $_.InstanceId }
                })
            }
        }
        @($grouped)
    }
}

function Collect-Performance {
    Safe-Collect 'Performance' {
        $counters = @(
            '\Memory\Available MBytes',
            '\Memory\Pages/sec',
            '\Memory\Page Faults/sec',
            '\Processor(_Total)\% Processor Time',
            '\Processor(_Total)\% Privileged Time',
            '\Processor(_Total)\% User Time',
            '\Processor(_Total)\% Idle Time',
            '\System\Processor Queue Length',
            '\System\Threads',
            '\System\Processes',
            '\PhysicalDisk(_Total)\Avg. Disk Queue Length',
            '\PhysicalDisk(_Total)\Disk Reads/sec',
            '\PhysicalDisk(_Total)\Disk Writes/sec'
        )
        $result = [ordered]@{}
        try {
            $samples = Get-Counter $counters -SampleInterval 1 -MaxSamples 1 -ErrorAction Stop
            foreach ($s in $samples.CounterSamples) {
                $key = ($s.Path -split '\\')[-1] -replace '[^a-zA-Z0-9]', '_'
                $result[$key] = [math]::Round($s.CookedValue, 2)
            }
        } catch {}
        $result
    }
}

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
