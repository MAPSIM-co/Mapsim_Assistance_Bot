# Isolated Windows Agent upgrade regression tests. No installed tasks, licenses,
# network endpoints or real executables are touched.
param([string]$Menu = (Join-Path $PSScriptRoot '../Dashboard_Release/mapsim-menu.ps1'))
$ErrorActionPreference = 'Stop'
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($Menu, [ref]$null, [ref]$errors)
if ($errors.Count) { throw 'Menu parse failed.' }
$functions = $ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] }, $true)
$names = @('Get-AgentBinaryVersion', 'Install-AgentBinary', 'Install-Agent', 'Get-AgentLauncher',
  'Get-AgentAction', 'Get-AgentTaskPaths', 'Sync-AgentTask', 'Test-NewerDashboardVersion', 'Update-AgentComponent', 'Test-AgentPresent',
    'Get-AgentInstalledVersion', 'Get-AgentVersionLabel', 'Get-AgentVersionRow', 'Get-AgentFileVersion',
    'Get-VersionRow', 'Write-MenuVersionLine', 'Get-MenuPlatformLabel',
    'Get-LatestDashboardTag', 'Update-Refresh')
foreach ($name in $names) {
  $fn = @($functions | Where-Object Name -eq $name)
  if ($fn.Count -ne 1) { throw "Missing function: $name" }
  Invoke-Expression $fn[0].Extent.Text
}
$fails = 0
function Assert([bool]$ok, [string]$message) {
  if ($ok) { Write-Host "ok: $message" } else { $script:fails++; Write-Host "FAIL: $message" }
}
$Work = Join-Path $env:TEMP ('mapsim-agent-test-' + [guid]::NewGuid().ToString('N'))
$AgentDir = Join-Path $Work 'agent'
$AgentExe = Join-Path $AgentDir 'dist/mapsim-license-agent.exe'
$AgentPy = Join-Path $AgentDir 'mapsim_license_agent.py'
$AgentTaskName = 'Test-Only-MapsimAgent'
$Repo = 'test-only/no-network'
$ConfigDir = Join-Path $Work 'config'
$UpdateCacheFile = Join-Path $ConfigDir 'update.json'
$UpdateCacheTtl = 900
$script:DashboardOffline = $true
$script:DashboardReleaseCalls = 0
New-Item -ItemType Directory -Force (Split-Path $AgentExe), (Join-Path $Work 'fixture') | Out-Null
$FixtureExe = Join-Path $Work 'fixture/mapsim-license-agent.exe'
Set-Content -LiteralPath $FixtureExe -Encoding ASCII 'Mapsim License Agent 2.3.5'
$Zip = Join-Path $Work 'fixture.zip'
Compress-Archive -Path $FixtureExe -DestinationPath $Zip
$Manifest = @{
  version = '2.3.5'
  artifacts = @(@{label='windows-x64';name='mapsim-license-agent-windows-x64.zip';
    sha256=(Get-FileHash $Zip).Hash.ToLowerInvariant();binary='mapsim-license-agent.exe';
    binary_sha256=(Get-FileHash $FixtureExe).Hash.ToLowerInvariant()})
}
$script:Offline = $false
$script:ReleaseCalls = 0
$script:VersionCalls = 0
$script:Warnings = @()
$script:Task = $null
$script:Paths = $null
$script:TaskWrites = 0
$script:FailTaskReadBack = $false
$script:FailInstalledVersion = $false
function Get-AgentAssetLabel { 'windows-x64' }
function Get-AgentRelease {
  $script:ReleaseCalls++
  if ($script:Offline) { return $null }
  return @{tag='agent-v2.3.5';ver=[version]'2.3.5'}
}
function Invoke-WebRequest {
  param($Uri, $OutFile, $TimeoutSec, [switch]$UseBasicParsing)
  if ($Uri -like '*manifest.json') { $Manifest | ConvertTo-Json -Depth 8 | Set-Content $OutFile }
  elseif ($Uri -like '*.zip.sha256') { Set-Content $OutFile ($Manifest.artifacts[0].sha256 + '  fixture.zip') }
  elseif ($Uri -like '*.zip') { Copy-Item $Zip $OutFile }
  else { throw "Unexpected mock request: $Uri" }
}
function Invoke-AgentQuiet {
  param($File, $Arguments)
  if ($File -eq 'schtasks.exe') {
    if (-not $script:Paths) { return @{Code=1;Text=''} }
    $command = [Security.SecurityElement]::Escape($script:Paths.File)
    $argumentsXml = [Security.SecurityElement]::Escape($script:Paths.Args)
    return @{Code=0;Text="<Task xmlns='http://schemas.microsoft.com/windows/2004/02/mit/task'><Actions><Exec><Command>$command</Command><Arguments>$argumentsXml</Arguments></Exec></Actions></Task>"}
  }
  if (($Arguments -join ' ') -ne '--version') { throw 'Only version probes are permitted.' }
  $script:VersionCalls++
  $text = [IO.File]::ReadAllText($File)
  if ($script:FailInstalledVersion -and $File -eq $AgentExe -and $text -match '2\.3\.5') {
    return @{Code=1;Text='Installed version probe failed.'}
  }
  return @{Code=0;Text=$text}
}
function Copy-DownloadMark { param($From, $To) }
function Write-MapsimError { param($Message, $Kind); $script:Warnings += $Message }
function Write-UpdateLog { param($Message) }
function Get-PythonExe { throw 'Python must not be queried when the standalone file exists.' }
function Install-AgentScript { throw 'Unexpected Python fallback.' }
function Get-ScheduledTask { param($TaskName, $ErrorAction); return $script:Task }
function New-ScheduledTaskAction { param($Execute, $Argument); return @{File=$Execute;Args=$Argument} }
function Set-ScheduledTask {
  param($TaskName, $Action, $ErrorAction)
  $script:TaskWrites++
  if (-not $script:FailTaskReadBack) { $script:Paths = $Action }
}
function New-AgentTask { throw 'An update must not create a removed schedule.' }
function Get-InstalledVersion { return '2.4.0' }
function Get-ReleaseTagList {
  $script:DashboardReleaseCalls++
  if ($script:DashboardOffline) { throw 'Offline test; no network request was made.' }
  return @('dashboard-v2.5.0')
}
try {
  New-Item -ItemType Directory -Force $ConfigDir | Out-Null
  @{ checked = [DateTimeOffset]::Now.ToUnixTimeSeconds(); tag = 'dashboard-v2.4.0' } |
    ConvertTo-Json | Set-Content $UpdateCacheFile -Encoding ASCII
  Assert ((Get-LatestDashboardTag) -eq 'dashboard-v2.4.0') 'ordinary dashboard metadata may reuse its fresh cache'
  Assert ($script:DashboardReleaseCalls -eq 0) 'fresh cache does not make a network lookup'
  Assert ((Get-LatestDashboardTag -Force) -eq '') 'forced dashboard lookup never returns stale latest after failure'
  Update-Refresh
  Assert ($script:UpdateLatest -eq '' -and -not $script:UpdateAvailable) 'failed confirmation clears a cached dashboard up-to-date claim'
  Update-Refresh -Force
  Assert ($script:UpdateLatest -eq '' -and -not $script:UpdateAvailable) 'forced dashboard status stays unknown offline'
  $script:DashboardOffline = $false
  Update-Refresh -Force
  Assert ($script:UpdateLatest -eq '2.5.0' -and $script:UpdateAvailable) 'a recovered dashboard lookup advertises the verified newer release'
  Assert ((Get-Content $UpdateCacheFile -Raw | ConvertFrom-Json).tag -eq 'dashboard-v2.5.0') 'successful dashboard lookup replaces cached metadata'

  Assert ((Get-AgentVersionLabel) -eq 'not installed') 'absent Agent stays visible as not installed'
  Set-Content $AgentPy 'AGENT_VERSION = "2.3.2"'
  Assert ((Get-AgentInstalledVersion) -eq '2.3.2') 'legacy Python-only installation reports its source version'
  $script:Offline = $true
  Assert (-not (Install-AgentBinary)) 'offline release lookup fails honestly'
  Assert ($script:ReleaseCalls -eq 1) 'first release lookup occurred'
  $script:Offline = $false
  $script:FailInstalledVersion = $true
  Assert (-not (Install-AgentBinary -Force)) 'failed initial read-back is not reported as installed'
  Assert (-not (Test-Path $AgentExe)) 'failed initial read-back leaves no unusable active EXE'
  $script:FailInstalledVersion = $false
  Assert (Install-AgentBinary -Force) 'explicit retry clears a failed lookup cache'
  Assert ($script:ReleaseCalls -eq 3) 'retry performs a new lookup'
  Assert ($script:AgentUpdateOutcome -eq 'updated') 'successful install records updated outcome'
  Assert ((Get-FileHash $AgentExe).Hash -eq (Get-FileHash $FixtureExe).Hash) 'installed standalone bytes match manifest'
  Set-Content (Join-Path (Split-Path $AgentExe) 'agent.version') '99.99.99'
  $script:AgentVersionProbe = $null
  Assert ((Get-AgentBinaryVersion) -eq '2.3.5') 'stale version sidecar is not trusted'
  Assert ((Get-AgentInstalledVersion) -eq '2.3.5') 'standalone identity wins over old Python source'
  $MapsimMenuVersion = '1.7.5'
  $header = (Write-MenuVersionLine 6>&1 | Out-String)
  Assert ($header -match 'licence agent 2.3.5') 'real header includes standalone Agent version'
  $script:FailInstalledVersion = $true; $script:AgentVersionProbe = $null
  Assert ((Get-AgentVersionLabel) -eq 'unknown') 'unreadable EXE never falls back to stale Python version'
  Assert ((Get-AgentVersionRow).kind -eq 'unknown') 'failed probe is not displayed as current'
  $script:FailInstalledVersion = $false
  $script:Offline = $true
  Assert ((Get-AgentVersionRow).kind -eq 'unknown') 'offline release status is not green'
  $script:Offline = $false
  $gui = @($functions | Where-Object Name -eq 'Show-Title')[0].Extent.Text
  Assert ($gui -match 'Write-MenuVersionLine') 'GUI title uses the same Agent-aware header'
  $null = Get-AgentBinaryVersion
  $before = $script:VersionCalls
  $null = Get-AgentBinaryVersion
  Assert ($script:VersionCalls -eq $before) 'unchanged binary reuses hash-bound version probe'
  $script:AgentLauncher = @{File=$FixtureExe;Args=@($AgentPy)}
  $launcher = Get-AgentLauncher -Quiet
  Assert ($launcher.File -eq $AgentExe -and $launcher.Args.Count -eq 0) 'EXE replaces a cached Python launcher'

  $script:Task = [pscustomobject]@{State='Disabled';Trigger='original';Principal='original'}
  $script:Paths = @{File=$AgentExe;Args='device-info'}
  Assert (Sync-AgentTask -Quiet -ExistingOnly) 'wrong arguments are repaired even when executable matches'
  Assert ($script:Paths.Args -eq 'refresh' -and $script:TaskWrites -eq 1) 'repaired action is read back'
  Assert ($script:Task.State -eq 'Disabled' -and $script:Task.Trigger -eq 'original' -and $script:Task.Principal -eq 'original') 'task settings and identity are not replaced'
  Assert (Sync-AgentTask -Quiet -ExistingOnly) 'correct action is idempotent'
  Assert ($script:TaskWrites -eq 1) 'idempotent reconciliation does not write again'
  $script:Paths = @{File='C:\Users\A & B\python.exe';Args='"agent.py" refresh'}
  Assert ((Get-AgentTaskPaths).File -eq 'C:\Users\A & B\python.exe') 'XML entities in task paths are decoded'
  Assert (Install-Agent -Force) 'normal installation reconciles Python-to-EXE task migration'
  Assert ($script:Paths.File -eq $AgentExe -and $script:Paths.Args -eq 'refresh') 'renewal now uses standalone action'
  $script:Paths = @{File=$AgentExe;Args='wrong'}
  $script:FailTaskReadBack = $true
  Assert (-not (Sync-AgentTask -Quiet -ExistingOnly)) 'unsuccessful task read-back is not accepted'
  $script:FailTaskReadBack = $false
  $script:Task = $null; $script:Paths = $null
  $before = $script:TaskWrites
  Assert (Sync-AgentTask -Quiet -ExistingOnly) 'a removed schedule stays removed during updates'
  Assert ($script:TaskWrites -eq $before) 'no schedule is created implicitly'

  $script:Offline = $true
  Assert (Install-Agent -Force) 'offline upgrade retains a usable installed EXE'
  Assert ($script:AgentUpdateOutcome -eq 'retained-existing' -and $script:Warnings.Count -gt 0) 'retention is visibly distinct from a successful upgrade'
  $script:Offline = $false
  Set-Content $AgentExe -Encoding ASCII 'Mapsim License Agent 2.3.2'
  $script:AgentVersionProbe = $null
  $oldHash = (Get-FileHash $AgentExe).Hash
  $Manifest.artifacts[0].binary_sha256 = ('0' * 64)
  Assert (-not (Install-AgentBinary -Force)) 'corrupt executable digest is refused'
  Assert ((Get-FileHash $AgentExe).Hash -eq $oldHash) 'failed integrity check preserves existing EXE'
  $Manifest.artifacts[0].binary_sha256 = (Get-FileHash $FixtureExe).Hash.ToLowerInvariant()
  $lock = [IO.File]::Open($AgentExe, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
  try {
    Assert (-not (Install-AgentBinary -Force)) 'locked executable is not reported as upgraded'
    Assert ((Get-FileHash $AgentExe).Hash -eq $oldHash) 'sharing violation preserves working executable'
  } finally { $lock.Dispose() }
  $script:FailInstalledVersion = $true
  Assert (-not (Install-AgentBinary -Force)) 'failed installed read-back rejects the upgrade'
  Assert ((Get-FileHash $AgentExe).Hash -eq $oldHash) 'failed read-back restores the previous executable'
  Assert ((Get-AgentBinaryVersion) -eq '2.3.2') 'rollback clears version cache and reports the restored version'
  $script:FailInstalledVersion = $false
  Assert (Install-AgentBinary -Force) 'verified upgrade replaces the old binary atomically'
  Assert ((Get-AgentBinaryVersion) -eq '2.3.5') 'installed upgrade version is read back'
  Assert ((Get-FileHash "$AgentExe.previous").Hash -eq $oldHash) 'prior executable is recoverable'
  foreach ($name in @('Invoke-AutoUpdatePass','Update-EverythingNow','Invoke-StartupUpdateCheck')) {
    $body = @($functions | Where-Object Name -eq $name)[0].Extent.Text
    Assert ($body -match 'Update-AgentComponent') "$name includes the Agent channel"
  }
} finally { Remove-Item -LiteralPath $Work -Recurse -Force }
if ($fails) { throw "$fails Agent regression test(s) failed." }
Write-Host 'Agent upgrade regression harness passed.'
