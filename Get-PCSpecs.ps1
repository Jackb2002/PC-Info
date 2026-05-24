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
function Collect-CPU           { Safe-Collect 'CPU'         { @{} } }
function Collect-Memory        { Safe-Collect 'Memory'      { @{} } }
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
