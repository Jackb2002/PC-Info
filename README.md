# PC-Info

A two-script PowerShell pipeline that collects exhaustive system information and renders it as a polished, self-contained HTML report. No external dependencies — everything runs offline using built-in Windows APIs (WMI/CIM, registry, storage, network, and security cmdlets).

---

## Scripts

| Script | Purpose |
|---|---|
| `Get-PCSpecs.ps1` | Collects system data and writes a timestamped `PC-Specs-<timestamp>.json` |
| `Render-Report.ps1` | Reads a JSON snapshot and produces a self-contained `PC-Specs-<timestamp>.html` report |

---

## Usage

```powershell
# Step 1 — collect
powershell -ExecutionPolicy Bypass -File .\Get-PCSpecs.ps1

# Step 2 — render (auto-opens in default browser)
powershell -ExecutionPolicy Bypass -File .\Render-Report.ps1

# Render a specific snapshot
powershell -ExecutionPolicy Bypass -File .\Render-Report.ps1 -JsonFile .\PC-Specs-20260524-181140.json
```

---

## Output files

Both output files are gitignored and never committed.

| File | Description |
|---|---|
| `PC-Specs-<timestamp>.json` | Structured snapshot — re-renderable at any time |
| `PC-Specs-<timestamp>.html` | Self-contained report — no internet connection required to open |

---

## Report sections

The HTML report covers the following sections, accessible via a fixed sidebar:

| Section | Data collected |
|---|---|
| OS & System | OS name, version, build, architecture, uptime, registered user, computer name, model, domain |
| BIOS / Motherboard | BIOS manufacturer, version, release date, SMBIOS version, Secure Boot state; board manufacturer, product, serial |
| CPU | Name, socket, cores, threads, clock speeds, L2/L3 cache, voltage, current load, per-core utilisation snapshot, registry feature flags |
| Memory | Total / available / in-use; per-DIMM capacity, speed, configured speed, type, form factor, manufacturer, part number, voltage; memory array ECC type; page file usage |
| GPU & Displays | Per-GPU name, VRAM, driver version and date, resolution, refresh rate; DirectX info; connected monitors |
| Storage | Physical disks with interface, firmware, and status; logical volumes with free space (colour-coded); per-disk health (temperature, wear, power-on hours) |
| Network | All adapters; active adapter IP/gateway/DNS/DHCP detail; TCP connections; listening ports (TCP + UDP); routing table; ARP neighbours; DNS cache |
| Peripherals | Audio devices; keyboards and pointing devices; chassis; battery; CPU cache (SMBIOS) |
| System State | All services grouped by status; startup entries (WMI + registry Run keys); scheduled tasks (non-Microsoft); top 30 processes by memory; last 50 error/warning events (7-day window) |
| Security | Windows Defender status, signature versions, last scan times; firewall profiles and rules; BitLocker volumes; local users and groups; UAC level |
| Developer Environment | .NET SDKs and runtimes; Node.js, npm, Python, pip, Java, Go, Rust; git global config; VS Code extensions; Visual Studio installs; WSL distros; PATH entries with duplicate detection; environment variables (sensitive keys excluded) |
| Devices | Full PnP device list grouped by class with status badges |
| Performance | Point-in-time counters: CPU, memory, disk queue, reads/sec, writes/sec, thread count, process count |
| Updates & Software | Last 20 installed Windows hotfixes; full installed software inventory from registry |

---

## Report design

- Dark theme, fixed left sidebar with anchor navigation
- Status badges: green OK, yellow warning, red error — applied to disk health, service states, Defender status, firewall profiles, user accounts
- Noisy sections (services, firewall rules, event log, installed software) start collapsed
- Fully self-contained — all CSS and JS are inlined, no CDN or network requests

---

## Requirements

- Windows PowerShell 5.1 or later
- Windows 10 / Windows 11
- Run as a standard user; some sections (BitLocker, certain firewall details) may return partial data without elevation

---

## Machine

This repo was developed and tested on:

| Component | Detail |
|---|---|
| Host | Windows desktop |
| CPU | AMD Ryzen 7 7800X3D (8c/8t, AM5) |
| RAM | 32 GB DDR5-6000 (Corsair 2x16 GB) |
| GPU | AMD Radeon RX 7800 XT |
| Motherboard | Gigabyte B650 EAGLE AX |
| OS | Windows 11 Pro Insider Preview |
