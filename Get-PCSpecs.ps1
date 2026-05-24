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

function Collect-OS            { Safe-Collect 'OS'          { @{} } }
function Collect-System        { Safe-Collect 'System'      { @{} } }
function Collect-BIOS          { Safe-Collect 'BIOS'        { @{} } }
function Collect-Motherboard   { Safe-Collect 'Motherboard' { @{} } }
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
