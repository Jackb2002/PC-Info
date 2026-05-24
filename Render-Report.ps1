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

function Badge([string]$text, [string]$type = 'neutral') {
    # type: ok | warn | error | neutral
    "<span class='badge badge-$type'>$(HtmlEncode $text)</span>"
}

function KV([string]$label, $value) {
    if ($null -eq $value -or "$value" -eq '') { return '' }
    "<tr><td class='kv-label'>$(HtmlEncode $label)</td><td class='kv-value'>$(HtmlEncode "$value")</td></tr>"
}

function KVTable([array]$rows) {
    "<table class='kv-table'>$($rows -join '')</table>"
}

function DataTable([string[]]$headers, [array]$rows) {
    $th = ($headers | ForEach-Object { "<th>$(HtmlEncode $_)</th>" }) -join ''
    $tbody = ($rows | ForEach-Object {
        $cells = ($_ | ForEach-Object { "<td>$(HtmlEncode "$_")</td>" }) -join ''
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

function Render-OS($d)          { if ($d.error) { return ErrorCard $d.error }; '<p>OS stub</p>' }
function Render-BIOS($d, $m)    { if ($d.error) { return ErrorCard $d.error }; '<p>BIOS stub</p>' }
function Render-CPU($d)         { if ($d.error) { return ErrorCard $d.error }; '<p>CPU stub</p>' }
function Render-Memory($d)      { if ($d.error) { return ErrorCard $d.error }; '<p>Memory stub</p>' }
function Render-GPU($d)         { if ($d.error) { return ErrorCard $d.error }; '<p>GPU stub</p>' }
function Render-Storage($d)     { if ($d.error) { return ErrorCard $d.error }; '<p>Storage stub</p>' }
function Render-Network($d)     { if ($d.error) { return ErrorCard $d.error }; '<p>Network stub</p>' }
function Render-Peripherals($audio, $input, $chassis, $battery, $cache) { '<p>Peripherals stub</p>' }
function Render-SystemState($d) { if ($d.error) { return ErrorCard $d.error }; '<p>SystemState stub</p>' }
function Render-Security($d)    { if ($d.error) { return ErrorCard $d.error }; '<p>Security stub</p>' }
function Render-DevEnv($d)      { if ($d.error) { return ErrorCard $d.error }; '<p>DevEnv stub</p>' }
function Render-Devices($d)     { if ($d.error) { return ErrorCard $d.error }; '<p>Devices stub</p>' }
function Render-Performance($d) { if ($d.error) { return ErrorCard $d.error }; '<p>Performance stub</p>' }
function Render-UpdatesSoftware($u, $s) { '<p>Updates stub</p>' }

# ── CSS ───────────────────────────────────────────────────────────────────────

$css = @'
/* filled in Task 11 */
body { font-family: sans-serif; background: #1a1a2e; color: #eaeaea; margin: 0; }
.collapsed .section-body { display: none; }
.toggle-icon { display: inline-block; transition: transform .2s; }
.section-card:not(.collapsed) .toggle-icon,
.subsection:not(.collapsed) .subsection-title .toggle-icon { transform: rotate(90deg); }
'@

# ── JS ────────────────────────────────────────────────────────────────────────

$js = @'
function toggleSection(el) {
    var card = el.parentElement;
    card.classList.toggle('collapsed');
}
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
