<#
.SYNOPSIS
  The Expert build catalogue: one compiled .ex5 per CPU target, one manifest.

.DESCRIPTION
  MetaEditor compiles an Expert for exactly one instruction set at a time -
  X64 Regular, AVX, AVX2 + FMA3 or AVX512 + FMA3 - and the terminal refuses to
  load a file built for instructions the CPU does not have. That refusal is the
  whole reason this tool exists: a single published binary is a single answer to
  every customer machine, and the answer is wrong for some of them.

  So the repository carries one build per target under Expert\Meta_trader_5\Experts\Mapsim_Assistance_Bot\<target>\ and
  this tool turns that folder into Expert\Meta_trader_5\Experts\Mapsim_Assistance_Bot\index.json, the file both menus
  and the shop read to decide which build belongs on a machine. Nothing is ever
  guessed from a file name here: the manifest holds the real SHA-256 and the real
  size of every build, so a customer can be told afterwards exactly what he was
  given and a wrong file cannot be passed off as the portable one.

  Modes
    Update  scan Expert\Meta_trader_5\Experts\Mapsim_Assistance_Bot and rewrite index.json.
    Sync    Update, then copy the x64-regular build over the packaged Expert at
            Expert\Meta_trader_5\Experts\Mapsim_Assistance_Bot\ - that path is
            what the shipped package and every already-installed menu download,
            so it always has to be the build that runs everywhere.
    Verify  check index.json against the files on disk and against the packaged
            copy. Exits 1 on any failure, which is what CI runs on.
    List    print the catalogue and what this machine qualifies for.

  The owner drops compiled files in; this tool does the bookkeeping. A build that
  is not in a recognised target folder is reported, never installed silently.

.EXAMPLE
  pwsh -File Tools\ea-builds.ps1 -Mode Sync
  pwsh -File Tools\ea-builds.ps1 -Mode Verify
#>
[CmdletBinding()]
param(
  [ValidateSet('Update', 'Sync', 'Verify', 'List')] [string]$Mode = 'Verify',
  # The repository root. Defaults to the folder that holds Tools\, so the tool
  # works from a checkout, from CI and from a tag archive alike.
  [string]$Root = '',
  # Optional owner drop-in tree: <target>/Mapsim_Assistance_Bot.ex5.
  # All four files are validated before importing; the originals are preserved.
  [string]$ImportFrom = '',
  [ValidatePattern('^$|^\d+\.\d+\.\d+$')] [string]$ExpertVersion = '',
  [switch]$Quiet,
  # Keep the timestamp the manifest already carries. CI regenerates the catalogue
  # and then asks git whether anything changed; without this switch the answer is
  # always yes because of a clock, which teaches everyone to ignore the check.
  [switch]$NoStamp
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$ExpertName = 'Mapsim_Assistance_Bot'
$Schema = 1
$IndexRel = 'Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/index.json'
# The same rows in a form a shell script can read without a JSON parser. Both menus
# - PowerShell and bash - parse exactly this file, so the two cannot disagree about
# which build a machine gets. index.json is for the shop, for CI and for people.
$TargetsRel = 'Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env'
$CanonicalRel = "Expert/Meta_trader_5/Experts/$ExpertName/x64-regular/$ExpertName.ex5"

# The vocabulary of CPU targets. rank orders them from most portable to most
# specific, requires is the set of CPU flags a machine must report to be allowed
# to run that build, and mandatory marks the build the product cannot ship
# without, because it is the only one guaranteed to load on every 64-bit CPU and
# the one the shop hands out to a browser that cannot inspect a CPU at all.
# Adding a target here is enough for the menus to start using it: they read the
# requirement list out of the manifest instead of hard-coding instruction sets.
$Targets = @(
  [pscustomobject]@{
    id = 'x64-regular'; label = 'X64 Regular'; rank = 10; requires = @()
    runs_on = 'every 64-bit CPU MetaTrader 5 runs on (x86-64 baseline)'
    mandatory = $true
    metaeditor = 'X64 Regular'
  }
  [pscustomobject]@{
    id = 'avx'; label = 'AVX'; rank = 20; requires = @('avx')
    runs_on = 'Intel from 2011 (Sandy Bridge), AMD from 2011 (Bulldozer)'
    mandatory = $false
    metaeditor = 'AVX'
  }
  [pscustomobject]@{
    id = 'avx2'; label = 'AVX2 + FMA3'; rank = 30; requires = @('avx2', 'fma')
    runs_on = 'Intel from 2013 (Haswell), AMD from 2015 (Excavator); hidden by many VMs and by Wine'
    mandatory = $false
    metaeditor = 'AVX2 + FMA3'
  }
  [pscustomobject]@{
    id = 'avx512'; label = 'AVX512 + FMA3'; rank = 40; requires = @('avx512f', 'fma')
    runs_on = 'a minority only: Intel server/HEDT 2017-2020, AMD Zen 4 and later; dropped on Intel Core since 2021'
    mandatory = $false
    metaeditor = 'AVX512 + FMA3'
  }
)

if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
# Forward slashes throughout: PowerShell accepts them on Windows, and the same
# file has to work on the Linux runner that verifies the catalogue in CI.
$Root = (Resolve-Path $Root).Path
$BuildsDir = Join-Path $Root 'Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot'
$IndexPath = Join-Path $Root $IndexRel
$TargetsPath = Join-Path $Root $TargetsRel
$CanonicalPath = Join-Path $Root $CanonicalRel
if (-not $ExpertVersion -and (Test-Path $IndexPath)) {
  $ExpertVersion = [string](Get-Content $IndexPath -Raw -Encoding UTF8 | ConvertFrom-Json).expert_version
}
if ($ExpertVersion -notmatch '^\d+\.\d+\.\d+$') {
  throw 'Supply -ExpertVersion with the actual EA code version; product tags are not EA version evidence.'
}

if ($ImportFrom) {
  if ($Mode -ne 'Sync') { throw '-ImportFrom requires -Mode Sync.' }
  $sourceRoot = (Resolve-Path -LiteralPath $ImportFrom -ErrorAction Stop).Path
  $imports = @()
  foreach ($target in $Targets) {
    $folder = Join-Path $sourceRoot $target.id
    $files = @(Get-ChildItem -LiteralPath $folder -File -Filter '*.ex5' -ErrorAction Stop)
    if ($files.Count -ne 1 -or $files[0].Name -cne "$ExpertName.ex5" -or $files[0].Length -le 0) {
      throw "The $($target.id) folder must contain exactly one nonempty $ExpertName.ex5."
    }
    $imports += [pscustomobject]@{ source = $files[0].FullName; id = $target.id; sha = (Get-FileHash $files[0].FullName -Algorithm SHA256).Hash }
  }
  foreach ($item in $imports) {
    $folder = Join-Path $BuildsDir $item.id
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    $destination = Join-Path $folder "$ExpertName.ex5"
    Copy-Item -LiteralPath $item.source -Destination $destination -Force -ErrorAction Stop
    if ((Get-FileHash $destination -Algorithm SHA256).Hash -ne $item.sha) { throw "Import verification failed: $($item.id)." }
  }
}

$script:fails = 0
$script:warns = 0

function Say([string]$Text) { if (-not $Quiet) { Write-Host $Text } }
function Pass([string]$Text) { Say "  ok      $Text" }
function Warn([string]$Text) { $script:warns++; Write-Host "  warn    $Text" -ForegroundColor Yellow }
function Fail([string]$Text) { $script:fails++; Write-Host "  FAIL    $Text" -ForegroundColor Red }

function Get-Sha256([string]$Path) {
  try { return (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant() } catch { return '' }
}

# A digest is printed short so a row stays readable on a console; the full value
# is what the menus compare.
function Short([string]$Hash) {
  if (-not $Hash) { return 'no digest' }
  if ($Hash.Length -le 12) { return $Hash }
  return $Hash.Substring(0, 12)
}

# One target folder, as the catalogue will record it. A folder that holds two
# .ex5 files is a mistake and says so instead of picking one: which build a
# customer gets must never depend on a directory listing order.
function Read-TargetFolder([string]$Id) {
  $dir = Join-Path $BuildsDir $Id
  $row = [ordered]@{
    id = $Id; present = $false; path = ''; bytes = 0; sha256 = ''; name = ''
  }
  if (-not (Test-Path $dir)) { return [pscustomobject]$row }
  $files = @(Get-ChildItem $dir -Filter '*.ex5' -File -ErrorAction SilentlyContinue | Sort-Object Name)
  if ($files.Count -eq 0) { return [pscustomobject]$row }
  $pick = if ($files.Count -eq 1) { $files[0] } else { $null }
  if (-not $pick) {
    throw "${Id}: multiple .ex5 files are ambiguous; keep exactly one build per target folder."
  }
  if ($pick.Name -ne "$ExpertName.ex5") {
    Warn "${Id}: the build is named '$($pick.Name)'; the packaged name is '$ExpertName.ex5' (Sync renames it)."
  }
  $row['present'] = $true
  $row['name'] = $pick.Name
  $row['path'] = "Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/$Id/$($pick.Name)"
  $row['bytes'] = [int64]$pick.Length
  $row['sha256'] = Get-Sha256 $pick.FullName
  return [pscustomobject]$row
}

function Rename-StrayBuilds {
  foreach ($t in $Targets) {
    $dir = Join-Path $BuildsDir $t.id
    if (-not (Test-Path $dir)) { continue }
    $files = @(Get-ChildItem $dir -Filter '*.ex5' -File -ErrorAction SilentlyContinue | Sort-Object Name)
    if ($files.Count -ne 1) { continue }
    if ($files[0].Name -eq "$ExpertName.ex5") { continue }
    $target = Join-Path $dir "$ExpertName.ex5"
    Move-Item -Force $files[0].FullName $target
    Say "  renamed $($t.id) : $($files[0].Name) -> $ExpertName.ex5"
  }
}

function New-Index {
  $entries = @()
  foreach ($t in $Targets) {
    $found = Read-TargetFolder $t.id
    $entry = [ordered]@{
      id = $t.id
      label = $t.label
      rank = $t.rank
      requires = @($t.requires)
      runs_on = $t.runs_on
      metaeditor = $t.metaeditor
      mandatory = $t.mandatory
      install_as = "$ExpertName.ex5"
      present = [bool]$found.present
      path = $found.path
      sha256 = $found.sha256
      bytes = [int64]$found.bytes
    }
    $entries += [pscustomobject]$entry
  }
  $present = @($entries | Where-Object { $_.present })
  # InvariantCulture, because the maintainer's Windows speaks fa-IR: a plain
  # ToString() there would write a Jalali year in Persian digits into a file the
  # menus parse, and the CI comparison would fail for the wrong reason.
  $stamp = ([DateTime]::UtcNow).ToString('yyyy-MM-ddTHH:mm:ssZ',
    [Globalization.CultureInfo]::InvariantCulture)
  if ($NoStamp) {
    # Read as text, not through ConvertFrom-Json. PowerShell 7 recognises an
    # ISO-8601 string and returns a DateTime, so re-serialising it wrote
    # '12/09/2026 02:41:29' on the CI runner where PowerShell 5.1 had kept the
    # original characters - a byte difference in the manifest that has nothing to
    # do with the builds it describes.
    $raw = ''
    if (Test-Path $IndexPath) { $raw = Get-Content $IndexPath -Raw -Encoding UTF8 }
    if ($raw -match '"generated_utc"\s*:\s*"([^"]+)"') { $stamp = $Matches[1] }
  }
  $index = [ordered]@{
    schema = $Schema
    expert = $ExpertName
    expert_version = $ExpertVersion
    version_source = 'owner-confirmed MQL source'
    generated_by = 'Tools/ea-builds.ps1'
    generated_utc = $stamp
    # The build a machine gets when nothing else can be decided, and the one the
    # shop publishes: a browser cannot look at a CPU, so the website's copy of
    # this product is always the portable build.
    default_target = 'x64-regular'
    # Highest rank first: what a menu that wants the most capable supported
    # build should try before it falls back.
    preference = @($present | Sort-Object { -[int]$_.rank } | ForEach-Object { $_.id })
    packaged_copy = $CanonicalRel
    # Every target, published or not: a menu that knows avx2 exists but is absent
    # can say so, instead of staying silent about a build the seller can add.
    targets = @($entries | Sort-Object { [int]$_.rank } | ForEach-Object { [pscustomobject]$_ })
  }
  return [pscustomobject]$index
}

# A JSON writer whose bytes belong to this script and to no PowerShell version.
# ConvertTo-Json is not stable across shells: Windows PowerShell 5.1 emits
# '"key":  value' with four-space indents, PowerShell 7 emits '"key": value' with
# two, and a catalogue committed from one machine then regenerated on the CI runner
# differs by formatting alone. The file is parsed by Verify, by the shop and by
# people, never by a shell (the menus read targets.env), so the layout is free to be
# chosen once, here: two-space indents, one space after the colon, {} and [] for
# empty containers, LF, trailing newline.
function Format-JsonString([string]$Value) {
  $sb = New-Object Text.StringBuilder
  foreach ($ch in $Value.ToCharArray()) {
    if ($ch -eq '"') { [void]$sb.Append('\"') }
    elseif ($ch -eq '\') { [void]$sb.Append('\\') }
    elseif ($ch -eq "`n") { [void]$sb.Append('\n') }
    elseif ($ch -eq "`r") { [void]$sb.Append('\r') }
    elseif ($ch -eq "`t") { [void]$sb.Append('\t') }
    elseif ([int]$ch -lt 32) { [void]$sb.Append('\u' + ([int]$ch).ToString('x4', [Globalization.CultureInfo]::InvariantInfo)) }
    else { [void]$sb.Append($ch) }
  }
  return '"' + $sb.ToString() + '"'
}

function Format-Json($Value, [int]$Depth) {
  $pad = ''.PadLeft($Depth * 2)
  $inner = ''.PadLeft(($Depth + 1) * 2)
  if ($null -eq $Value) { return 'null' }
  if ($Value -is [bool]) { return $(if ($Value) { 'true' } else { 'false' }) }
  if ($Value -is [string]) { return Format-JsonString $Value }
  if ($Value -is [System.Collections.IDictionary]) {
    $parts = @()
    foreach ($key in @($Value.Keys)) {
      $parts += ($inner + (Format-JsonString ([string]$key)) + ': ' + (Format-Json $Value[$key] ($Depth + 1)))
    }
    if ($parts.Count -eq 0) { return '{}' }
    return "{`n" + ($parts -join ",`n") + "`n$pad}"
  }
  if ($Value -is [System.Array]) {
    # Built by index, never through the pipeline: PowerShell unwraps a
    # single-element array on the way out and one row would stop being a list.
    $items = @($Value)
    $parts = @()
    for ($i = 0; $i -lt $items.Count; $i++) {
      $parts += ($inner + (Format-Json $items[$i] ($Depth + 1)))
    }
    if ($parts.Count -eq 0) { return '[]' }
    return "[`n" + ($parts -join ",`n") + "`n$pad]"
  }
  if ($Value -is [Management.Automation.PSCustomObject]) {
    $props = @($Value.PSObject.Properties)
    if ($props.Count -eq 0) { return '{}' }
    $parts = @()
    foreach ($p in $props) {
      $parts += ($inner + (Format-JsonString $p.Name) + ': ' + (Format-Json $p.Value ($Depth + 1)))
    }
    return "{`n" + ($parts -join ",`n") + "`n$pad}"
  }
  if ($Value -is [double] -or $Value -is [single] -or $Value -is [decimal]) {
    return $Value.ToString([Globalization.CultureInfo]::InvariantInfo)
  }
  return [string]$Value
}

function Write-IndexFile($index) {
  New-Item -ItemType Directory -Force $BuildsDir | Out-Null
  # LF and no BOM, and a final newline: a text file without one shows up in git as
  # "\ No newline at end of file", which is a difference no parser cares about and
  # every reviewer has to look at.
  $json = (Format-Json $index 0) -replace "`r`n", "`n"
  [IO.File]::WriteAllText($IndexPath, $json + "`n", (New-Object Text.UTF8Encoding($false)))
  Say "  wrote $IndexRel"
}

# id|present|rank|requires|sha256|bytes|install_as|path, one target per line, plus
# the two scalars a menu needs before it looks at any row. No quoting, no nesting:
# a field is chosen by splitting on '|', which both shells do in one line.
function Get-TargetRows($index) {
  $rows = @(
    "schema|$Schema",
    "expert_version|$($index.expert_version)",
    "default|$($index.default_target)",
    "packaged|$($index.packaged_copy)"
  )
  foreach ($t in $index.targets) {
    $rows += ( @("$($t.id)", $(if ($t.present) { '1' } else { '0' }), $t.rank, (@($t.requires) -join '+'), $t.sha256, $t.bytes, $t.install_as, $t.path) -join '|' )
  }
  return $rows
}

function Write-TargetsFile($index) {
  New-Item -ItemType Directory -Force $BuildsDir | Out-Null
  # The rows are spliced with + rather than as an element of @(): an array nested
  # inside the join list would be written as the word System.Object[].
  $body = (@(
    '# Mapsim Expert build catalogue - generated by Tools/ea-builds.ps1, do not edit by hand.',
    '# One CPU target per line: id|present|rank|requires|sha256|bytes|install_as|path',
    '# present=0 means the target is known but no build of it has been published.'
  ) + @(Get-TargetRows $index)) -join "`n"
  [IO.File]::WriteAllText($TargetsPath, $body + "`n", (New-Object Text.UTF8Encoding($false)))
  Say "  wrote $TargetsRel"
}

function Read-IndexFile {
  if (-not (Test-Path $IndexPath)) { return $null }
  try { return Get-Content $IndexPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return 'broken' }
}

# Any .ex5 sitting in Expert\Meta_trader_5\Experts\Mapsim_Assistance_Bot but not inside a target folder: a build that
# no selector can find. Caught here because it is otherwise invisible.
function Read-StrayBuilds {
  if (-not (Test-Path $BuildsDir)) { return @() }
  $known = @($Targets | ForEach-Object { (Join-Path $BuildsDir $_.id).ToLowerInvariant() })
  return @(Get-ChildItem $BuildsDir -Recurse -Filter '*.ex5' -File -ErrorAction SilentlyContinue |
    Where-Object { $known -notcontains $_.Directory.FullName.ToLowerInvariant() })
}

Say "Expert build catalogue ($Mode) in $Root"

switch ($Mode) {
  'Update' {
    $index = New-Index
    Write-IndexFile $index
    Write-TargetsFile $index
    foreach ($t in $index.targets) {
      if ($t.present) { Pass "$($t.id) : $($t.bytes) B  $(Short $t.sha256)" }
      else { Say "  --      $($t.id) : not published" }
    }
    if (-not (@($index.targets | Where-Object { $_.present -and $_.id -eq 'x64-regular' }))) {
      Fail "no x64-regular build: the portable build is mandatory (compile MetaEditor's 'X64 Regular')."
    }
  }
  'Sync' {
    Rename-StrayBuilds
    $index = New-Index
    $reg = @($index.targets | Where-Object { $_.id -eq 'x64-regular' })[0]
    if (-not $reg -or -not $reg.present) {
      Fail 'no x64-regular build to publish - nothing was copied to the package.'
    } else {
      $source = Join-Path $Root $reg.path
      New-Item -ItemType Directory -Force (Split-Path -Parent $CanonicalPath) | Out-Null
      if ([IO.Path]::GetFullPath($source) -ne [IO.Path]::GetFullPath($CanonicalPath)) {
        Copy-Item -Force $source $CanonicalPath
      }
      Pass "packaged Expert updated from $($reg.id): $((Get-Item $CanonicalPath).Length) B"
    }
    Write-IndexFile $index
    Write-TargetsFile $index
  }
  'Verify' {
    $index = Read-IndexFile
    if ($null -eq $index) { Fail "$IndexRel is missing - run Tools/ea-builds.ps1 -Mode Update." }
    elseif ($index -eq 'broken') { Fail "$IndexRel is not valid JSON." }
    else {
      Pass "$IndexRel parses (schema $($index.schema), generated $($index.generated_utc))"
      if ([string]$index.expert_version -cne $ExpertVersion) { Fail 'EA code version differs from the requested version.' }
      if ([int]$index.schema -ne $Schema) { Fail "schema $($index.schema) is not what this tool writes ($Schema)." }
      $ids = @($index.targets | ForEach-Object { $_.id })
      foreach ($t in $Targets) {
        $diskRow = Read-TargetFolder $t.id
        $matches = @($index.targets | Where-Object { $_.id -eq $t.id })
        if ($matches.Count -ne 1) { Fail "$($t.id) must occur exactly once in the manifest."; continue }
        $row = $matches[0]
        if ([bool]$row.present -ne [bool]$diskRow.present) { Fail "$($t.id) presence differs from the target folder." }
        if ($row.present -and ($row.path -cne $diskRow.path -or [int64]$row.bytes -le 0 -or [string]$row.sha256 -notmatch '^[a-f0-9]{64}$')) {
          Fail "$($t.id) has invalid path, size or digest metadata."
        }
        if ([int]$row.rank -ne $t.rank -or (@($row.requires) -join '+') -cne (@($t.requires) -join '+') -or $row.install_as -cne "$ExpertName.ex5") {
          Fail "$($t.id) has incorrect CPU requirements, rank or installed filename."
        }
        if (-not $row) {
          if ($t.mandatory) { Fail "$($t.id) is missing from the manifest." }
          else { Say "  --      $($t.id) : not listed (optional)" }
          continue
        }
        if (-not $row.present) {
          if ($t.mandatory) { Fail "$($t.id) is marked absent, and it is the build every machine needs." }
          else { Say "  --      $($t.id) : not published" }
          continue
        }
        $file = Join-Path $Root $row.path
        if (-not (Test-Path $file)) { Fail "$($t.id) : $($row.path) is not in the repository."; continue }
        $bytes = [int64](Get-Item $file).Length
        $sha = Get-Sha256 $file
        if ($bytes -ne [int64]$row.bytes) { Fail "$($t.id) : the manifest says $([int64]$row.bytes) bytes, the file is $bytes." }
        elseif ($sha -ne [string]$row.sha256) { Fail "$($t.id) : the manifest digest is not the file's digest." }
        else { Pass "$($t.id) : $bytes B  $(Short $sha)" }
      }
      if ([string]$index.default_target -cne 'x64-regular') { Fail 'default_target must be x64-regular.' }
      if ([string]$index.default_target -notin $ids) { Fail "default_target '$($index.default_target)' is not in the manifest." }
      else {
        $dflt = @($index.targets | Where-Object { $_.id -eq [string]$index.default_target })[0]
        if (-not $dflt.present) { Fail "default_target '$($index.default_target)' has no published build." }
      }
      # The packaged copy is what an already-installed menu downloads. If it is
      # not the portable build, the customers who never update the menu are the
      # ones who find out.
      if (-not (Test-Path $CanonicalPath)) { Fail "the packaged Expert ($CanonicalRel) is missing." }
      else {
        $canon = Get-Sha256 $CanonicalPath
        $reg = @($index.targets | Where-Object { $_.id -eq 'x64-regular' })[0]
        if (-not $reg -or -not $reg.present) { Warn 'the packaged Expert cannot be compared - no x64-regular build.' }
        elseif ($canon -ne [string]$reg.sha256) {
          Fail "the packaged Expert is not the x64-regular build - run Tools/ea-builds.ps1 -Mode Sync."
        } else { Pass "the packaged Expert is the portable build ($(Short $canon))" }
      }
      $stray = @(Read-StrayBuilds)
      foreach ($s in $stray) { Fail "unmanaged build in the catalogue: $($s.FullName.Substring($Root.Length + 1))" }
      if ($stray.Count -eq 0) { Pass 'no .ex5 outside a target folder' }
      # The row file is what the menus actually read. It has to say the same thing
      # as the manifest, and it is regenerated and compared rather than trusted.
      if (-not (Test-Path $TargetsPath)) { Fail "$TargetsRel is missing - the menus have nothing to read."
      } else {
        $want = @(Get-TargetRows $index)
        $have = @(Get-Content $TargetsPath | Where-Object { $_ -and $_ -notmatch '^#' })
        $same = ($have.Count -eq $want.Count)
        if ($same) {
          for ($i = 0; $i -lt $want.Count; $i++) {
            if ($have[$i] -cne $want[$i]) { $same = $false; Fail "$TargetsRel line $($i + 1): '$($have[$i])', expected '$($want[$i])'."; break }
          }
        }
        if ($same) { Pass "$TargetsRel matches the manifest ($($have.Count) rows)" }
        else { Fail "$TargetsRel is stale - run Tools/ea-builds.ps1 -Mode Update." }
      }
    }
  }
  'List' {
    $index = Read-IndexFile
    if (-not $index -or $index -eq 'broken') { Fail "no readable $IndexRel"; break }
    foreach ($t in $index.targets) {
      if ($t.present) { Say ("  {0,-12} {1,9} B  {2}  needs: {3}" -f $t.id, [int64]$t.bytes, (Short ([string]$t.sha256)), (@($t.requires) -join '+')) }
      else { Say ("  {0,-12} {1}" -f $t.id, '(not published)') }
    }
    Say "  default    $($index.default_target)"
  }
}

if ($Mode -in @('Update', 'Sync')) {
  $stray = @(Read-StrayBuilds)
  foreach ($s in $stray) { Warn "not in any target folder, so no menu will use it: $($s.Name)" }
}

if ($script:fails -gt 0) {
  Write-Host "catalogue check failed: $($script:fails) problem(s), $($script:warns) warning(s)." -ForegroundColor Red
  exit 1
}
Say "catalogue ok ($($script:warns) warning(s))."
exit 0
