# Offline harness for menu 1.7.5: the Expert build catalogue, the licence handoff,
# the uninstall submenu and the Windows snapshot / data source parity.
#
# Nothing here touches an installed product. The functions are lifted out of the
# menu file by the parser, given the script-level variables they read, and asked the
# questions a customer's machine would ask - which build exists, which one is mine,
# what happens when the digest does not match, and whether the Persian screen says
# any of it in Persian.
# Run it from a checkout with no arguments: it finds Dashboard_Release\mapsim-menu.ps1
# beside the Tools\ folder it lives in. Pass -Menu to test a working copy instead.
param(
  [string]$Menu = '',
  [string]$RepoDir = ''
)
$ErrorActionPreference = 'Stop'
if (-not $Menu) {
  $here = Split-Path $PSCommandPath -Parent
  $neighbour = Join-Path (Split-Path $here -Parent) 'Dashboard_Release\mapsim-menu.ps1'
  if (Test-Path $neighbour) {
    $Menu = (Resolve-Path $neighbour).Path
  } else {
    $Menu = 'd:\MP\Mapsim\Mapsim Bot\Source code\V1\_scratch\ea-fix\mapsim-menu.ps1'
  }
}
if (-not $RepoDir) {
  $candidate = Split-Path (Split-Path $Menu -Parent) -Parent
  if (Test-Path (Join-Path $candidate 'Tools\ea-builds.ps1')) { $RepoDir = $candidate }
  else { $RepoDir = 'd:\MP\GitHub\Mapsim_Assistance_Bot' }
}
$Work = Join-Path $env:TEMP ('mapsim-ea-172-' + [guid]::NewGuid().ToString('N'))
$originalBuildPolicy = $env:MAPSIM_EA_BUILD
$env:MAPSIM_EA_BUILD = ''
New-Item -ItemType Directory -Force $Work | Out-Null

$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($Menu, [ref]$null, [ref]$parseErrors)
$fails = 0
function Assert([bool]$Condition, [string]$What) {
  if ($Condition) { Write-Host "  ok    $What" }
  else { $script:fails++; Write-Host "  FAIL  $What" -ForegroundColor Red }
}

Write-Host '--- 1. the file parses and the false claims are gone'
Assert ($parseErrors.Count -eq 0) "parser reports no error ($($parseErrors.Count))"
$funcs = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
$install = @($funcs | Where-Object { $_.Name -eq 'Install-Ea' })[0]
Assert ($null -ne $install) 'Install-Ea exists'
$body = $install.Extent.Text
# Comments may name the strings they replaced - that is history, not output. Only the
# code that runs is held to the promise.
$code = (@($body -split "`r?`n" | Where-Object { $_.TrimStart() -notmatch '^#' }) -join "`n")
Assert ($code -notmatch '32-bit Windows build') 'Install-Ea no longer calls a file 32-bit'
Assert ($code -notmatch "match 'win'") "Install-Ea no longer filters names on 'win'"
Assert ($code -notmatch 'no Windows build found') 'the invented "no Windows build found" note is gone'
$live = @(Get-Content $Menu | Where-Object { $_.TrimStart() -notmatch '^#' } |
  Where-Object { $_ -match '32-bit Windows build|no Windows build found' })
Assert ($live.Count -eq 0) "no line outside a comment repeats the old claim ($($live.Count) left)"
Assert ($body -match 'Read-EaBuildCatalogue') 'Install-Ea reads the build catalogue'
Assert ($body -match 'does not match|not the file that was published') 'Install-Ea checks the published digest'
foreach ($name in @('Read-EaBuildText', 'Read-EaBuildCatalogue', 'Get-EaBuildPolicy', 'Select-EaBuild', 'Get-EaCpuProfile', 'Repair-EaBuild', 'Get-EaInstalledTarget', 'Get-EaLoadFault', 'Get-EaRequiredArch')) {
  Assert (@($funcs | Where-Object { $_.Name -eq $name }).Count -eq 1) "$name is defined once"
}
$versionLine = (Get-Content $Menu | Where-Object { $_ -match '^\$MapsimMenuVersion = ' } | Select-Object -First 1)
Assert ($versionLine -match "'1\.9\.0'") "menu version is 1.9.0 ($($versionLine.Trim()))"
# Menu box graphics regression (1.7.4): the group heading must pad to the full
# 79-column frame (it used to use "79 - 3", leaving the bar one column short),
# the Agent renewal row must format its timestamps locale-independently (a raw
# DateTime changed width per machine and overflowed the box), and the row
# renderer must clamp any over-wide value so the frame can never break.
$menuRaw = Get-Content $Menu -Raw
Assert ($menuRaw -notmatch '\$pad = 79 - 3 - \$Text\.Length') 'Ui-Head pads to the full 79-column frame'
Assert ($menuRaw -match 'MM-dd HH:mm') 'Agent renewal row uses a locale-independent timestamp'
Assert ($menuRaw -match '\$max = 77 - \$lab - 2') 'Ui-Row clamps over-wide values to the frame'

# Uninstall submenu regression (1.7.5): item 8 must open a granular submenu, not
# wipe everything, and it must follow the keep-data standard - the analysis
# database and the licence survive unless the clean path (which backs up first)
# is chosen, and the Expert is removed only with MetaTrader closed.
Assert ($menuRaw -match 'function Show-UninstallMenu') 'item 8 opens a dedicated uninstall submenu'
foreach ($uf in @('Uninstall-Dashboard','Uninstall-Agent','Uninstall-Ea','Uninstall-Menu','Clear-LogsCaches','Uninstall-KeepData','Uninstall-Clean','Backup-UserData','Test-Mt5Running')) {
  Assert (@($funcs | Where-Object { $_.Name -eq $uf }).Count -eq 1) "$uf is defined once"
}
Assert ($menuRaw -match "'8'\s*\{\s*Show-UninstallMenu") 'the main menu wires 8 to the submenu'
$keepBody = (@($funcs | Where-Object { $_.Name -eq 'Remove-AllKeepData' }))[0].Extent.Text
Assert ($keepBody -notmatch 'Remove-Item .*\$ConfigDir' -and $keepBody -notmatch 'Remove-Item .*\$LicenseDir') 'the keep-data path never deletes the config or licence folder'
$cleanBody = (@($funcs | Where-Object { $_.Name -eq 'Uninstall-Clean' }))[0].Extent.Text
Assert ($cleanBody -match 'Backup-UserData') 'the clean uninstall writes a backup before it deletes'
$eaSilent = (@($funcs | Where-Object { $_.Name -eq 'Uninstall-EaSilent' }))[0].Extent.Text
Assert ($eaSilent -match 'Test-Mt5Running') 'the Expert is only removed with MetaTrader closed'

# Clean uninstall completeness (1.7.6): the owner's report was that a clean
# uninstall left a process in Task Manager, kept the AppData folders and left the
# desktop icon. Three separate causes on Windows - a renewal Agent process was
# never stopped, the folder holding the running mapsim-menu.ps1 cannot be deleted
# from the process that is executing it, and [Environment]::GetFolderPath('Desktop')
# can miss a OneDrive-redirected desktop. Each now has a dedicated helper.
foreach ($nf in @('Stop-MapsimProcesses', 'Schedule-DeferredCleanup')) {
  Assert (@($funcs | Where-Object { $_.Name -eq $nf }).Count -eq 1) "$nf is defined once"
}
$deskBody = (@($funcs | Where-Object { $_.Name -eq 'Remove-DesktopShortcuts' }))[0].Extent.Text
Assert ($deskBody -match 'OneDrive') 'the desktop sweep also searches the OneDrive-redirected desktop'
Assert ($deskBody -match 'CommonDesktopDirectory') 'the desktop sweep also searches the public desktop'
Assert ($deskBody -match 'CreateShortcut') 'a renamed shortcut is matched by its target'
Assert ($cleanBody -match 'Stop-MapsimProcesses') 'the clean uninstall stops every Mapsim process, not just the dashboard'
Assert ($cleanBody -match 'Schedule-DeferredCleanup') 'the clean uninstall finishes the locked folder after exit'
Assert ($keepBody -match 'Schedule-DeferredCleanup') 'the keep-data path finishes the menu folder after exit'

# Licence cycle regression (1.7.7): removing the licence and activating the same
# serial again on the SAME machine reported "belongs to another machine", because the
# Agent deleted ~/.mapsim\device.json and the server re-bound the seat to a new
# device_id. The menu now preserves that identity around every licence removal (this
# protects machines still on an older published Agent binary), and the local-only
# integrity verdicts are explained as a refresh, not a server lock.
Assert (@($funcs | Where-Object { $_.Name -eq 'Protect-DeviceIdentity' }).Count -eq 1) 'Protect-DeviceIdentity is defined once'
$removeLeaseBody = (@($funcs | Where-Object { $_.Name -eq 'Remove-AgentLease' }))[0].Extent.Text
Assert ($removeLeaseBody -match 'Protect-DeviceIdentity') 'item 8 keeps the device identity across the licence removal'
$uninstallAgentBody = (@($funcs | Where-Object { $_.Name -eq 'Uninstall-Agent' }))[0].Extent.Text
Assert ($uninstallAgentBody -match 'Protect-DeviceIdentity') 'revoking via the Agent uninstall keeps the device identity'
Assert ($menuRaw -match '\[IO\.File\]::WriteAllText') 'the preserved device.json is written BOM-free'
$nextBody = (@($funcs | Where-Object { $_.Name -eq 'Get-LicenceNextStep' }))[0].Extent.Text
Assert ($nextBody -match 'DEVICE_MISMATCH') 'Get-LicenceNextStep explains a device mismatch as a local refresh'
Assert ($nextBody -match 'rebind this computer') 'a device mismatch offers a rebind fallback so a diverged machine is never stranded'
Assert ($nextBody -match 'LEASE_TAMPERED') 'Get-LicenceNextStep explains a tampered lease as a local file, not a server lock'

# Error reporting (1.7.9): the dashboard used to answer every block with the one
# sentence "This licence is locked", so eight different faults looked identical and
# a remote diagnosis was guesswork. Gate 2.2.0 adds a reason and a technical line,
# and the menu has to print both instead of dropping them.
$licStatusBody = (@($funcs | Where-Object { $_.Name -eq 'Show-LicenseStatus' }))[0].Extent.Text
foreach ($field in @('detail', 'technical')) {
  Assert ($licStatusBody -match "Get-LicenseField \`$text '$field'") "Show-LicenseStatus reads the $field from the dashboard"
}
Assert ($licStatusBody -match 'why\s+: \$detail') 'the reason is printed, not only the verdict'
Assert ($licStatusBody -match 'code\s+: \$technical') 'the error code is printed so a screenshot is enough'
foreach ($state in @('CLOCK_SKEW', 'REVOKED', 'SUSPENDED', 'BANNED_SECURITY', 'BANNED_ADMIN')) {
  Assert ($nextBody -match $state) "Get-LicenceNextStep knows $state"
}
Assert ($nextBody -match 'clock is behind') 'a rolled back clock is given as a Windows setting, not a lock'
Assert ($nextBody -match 'only support can open it again') 'a closed serial is told apart from a local file fault'
# The two new sentences must also carry a Persian value. The lookup falls back to
# the key when nothing matches, so a missing entry hides as one English line inside
# an otherwise Persian screen.
foreach ($key in @('clock is behind the last licence check', 'the licence server closed this serial')) {
  $line = @(Get-Content $Menu | Where-Object { $_ -match ([regex]::Escape($key)) })
  Assert ($line.Count -ge 2) "$key is both advice and dictionary entry ($($line.Count) found)"
  $translated = @($line | Where-Object { $_ -match "= '[^']*[\u0600-\u06FF]" })
  Assert ($translated.Count -ge 1) "$key has a Persian translation"
}

# Snapshot / data source parity (1.7.5): the option the Linux menu has had as 12.
# Windows now stores MAPSIM_SNAPSHOT, auto-detects the newest snapshot.json, and
# hands it to the dashboard on both the manual start and the auto-start task.
foreach ($sf in @('Show-SnapshotMenu','Get-CurrentSnapshot','Find-Snapshot','Resolve-SnapshotInput')) {
  Assert (@($funcs | Where-Object { $_.Name -eq $sf }).Count -eq 1) "$sf is defined once"
}
$envBody = (@($funcs | Where-Object { $_.Name -eq 'Write-EnvFile' }))[0].Extent.Text
Assert ($envBody -match 'MAPSIM_SNAPSHOT') 'Write-EnvFile persists the data source'
Assert ($menuRaw -match '\[string\]\$Snapshot') 'Write-EnvFile takes a snapshot parameter'
$startBody = (@($funcs | Where-Object { $_.Name -eq 'Start-Dashboard' }))[0].Extent.Text
Assert ($startBody -match "'--file'") 'Start-Dashboard passes the snapshot with --file'
$svcBody = (@($funcs | Where-Object { $_.Name -eq 'Install-Service' }))[0].Extent.Text
Assert ($svcBody -match '--file') 'the auto-start task passes the snapshot with --file'
Assert ($menuRaw -match "Ui-Item 'S' 'Snapshot file / data source'") 'the snapshot option is shown in the menu'

# The licence handoff. An argument list is not a private channel: every process on
# the machine can read a command line, and Windows copies it into the log of
# process creation, so a bought serial would survive the installation there too.
$handoff = @(Get-Content $Menu | Where-Object { $_.TrimStart() -notmatch '^#' } |
  Where-Object { $_ -match "(activate|refresh).*--serial" })
Assert ($handoff.Count -eq 0) "the serial is never an argument ($($handoff.Count) line(s) left)"
# 1.9.0: activation now asks which trading account the licence will be bound to
# before the serial is spent, so the argument list is built in $call instead of
# being a literal. The property this line guards has not moved: the serial still
# reaches the Agent on standard input only. The second assertion is the new half -
# the list that is allowed to carry --login/--broker/--terminal must start without
# any credential in it, so a future edit cannot add --serial by accident.
Assert ((Get-Content $Menu -Raw) -match 'Invoke-Agent \$call -Stdin \$serial') 'activate is handed the serial on stdin'
Assert ((Get-Content $Menu -Raw) -match '\$call = @\(''activate'', ''--yes''\)') 'the activate argument list carries no credential'
Assert ((Get-Content $Menu -Raw) -notmatch 'MAPSIM_SERIAL') 'the serial is not parked in the environment'
Assert ((Get-Content $Menu -Raw) -match '\$serial = \$null') 'the local copy of the serial is dropped afterwards'

# The script-level variables the functions read, then the functions themselves and
# the two translation tables, so the Persian screen can be tested too.
$Repo = 'MAPSIM-co/Mapsim_Assistance_Bot'
$ConfigDir = Join-Path $Work 'config'
$EaState = Join-Path $ConfigDir 'ea-state.env'
$EaCacheFile = Join-Path $ConfigDir 'ea-cache.json'
$EaSubFolder = 'Mapsim_Assistance_Bot'
$UpdateCacheTtl = 900
$script:MapsimLang = 'fa'
$assigns = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true) |
  Where-Object { $_.Left.Extent.Text -match '^\$script:(FaText|FaRules|FaWord)$' }
foreach ($a in $assigns) { Invoke-Expression $a.Extent.Text }
Invoke-Expression (($funcs | ForEach-Object { $_.Extent.Text }) -join "`n")
Assert ($script:FaText.Count -gt 10) "the Persian dictionary loaded ($($script:FaText.Count) entries)"
Assert ($script:FaRules.Count -gt 10) "the Persian rules loaded ($($script:FaRules.Count))"
Assert ($script:FaText.ContainsKey('Snapshot file / data source')) 'the snapshot option is translated into Persian'

Write-Host '--- 2. the catalogue the repository writes'
$cat = Read-EaBuildCatalogue (Join-Path $RepoDir 'Expert\Meta_trader_5\Experts\Mapsim_Assistance_Bot')
Assert ($null -ne $cat) 'targets.env parses'
Assert ($cat.version -eq '24.0.47') 'actual EA version is independent of product tags'
Assert ($cat.default -eq 'x64-regular') "default target: $($cat.default)"
Assert ($cat.rows.Count -eq 4) "four CPU targets listed ($($cat.rows.Count))"
$reg = @($cat.rows | Where-Object { $_.id -eq 'x64-regular' })[0]
Assert ($reg.present) 'x64-regular is published'
$disk = Join-Path $RepoDir 'Expert\Meta_trader_5\Experts\Mapsim_Assistance_Bot\x64-regular\Mapsim_Assistance_Bot.ex5'
Assert ($reg.bytes -eq (Get-Item $disk).Length) "its size matches the actual build ($($reg.bytes))"
foreach ($entry in $cat.rows) {
  Assert $entry.present "$($entry.id) is published"
  Assert ((Get-EaFileSha256 (Join-Path $RepoDir $entry.path)) -eq $entry.sha256) "$($entry.id) digest matches"
}
Assert ((Get-EaFileSha256 $disk) -eq $reg.sha256) 'the digest in the manifest is the digest of the file'
$avx = @($cat.rows | Where-Object { $_.id -eq 'avx2' })[0]
Assert ($avx.present -and $avx.requires -contains 'avx2' -and $avx.requires -contains 'fma') 'avx2 is published with independently required FMA'
Assert ($null -eq (Read-EaBuildCatalogue (Join-Path $Work 'nowhere'))) 'a missing catalogue reads as no catalogue'
$garbage = Join-Path $Work 'garbage'
New-Item -ItemType Directory -Force $garbage | Out-Null
Set-Content (Join-Path $garbage 'targets.env') -Value "# comment`n`ntotally wrong`n"
Assert ($null -eq (Read-EaBuildCatalogue $garbage)) 'an unparseable file reads as no catalogue, not as a crash'

Write-Host '--- 3. a catalogue with every target published'
$full = Read-EaBuildText @(
  '# test',
  'schema|1',
  'default|x64-regular',
  'packaged|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/Mapsim_Assistance_Bot.ex5',
  'x64-regular|1|10||aaaa|700000|Mapsim_Assistance_Bot.ex5|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/x64-regular/Mapsim_Assistance_Bot.ex5',
  'avx|1|20|avx|bbbb|700100|Mapsim_Assistance_Bot.ex5|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/avx/Mapsim_Assistance_Bot.ex5',
  'avx2|1|30|avx2+fma|cccc|700200|Mapsim_Assistance_Bot.ex5|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/avx2/Mapsim_Assistance_Bot.ex5',
  'avx512|1|40|avx512f+fma|dddd|700300|Mapsim_Assistance_Bot.ex5|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/avx512/Mapsim_Assistance_Bot.ex5'
)
Assert (@($full.rows | Where-Object { $_.present }).Count -eq 4) 'all four builds are seen as published'

# The machine profiles the selector may be handed: a Linux box that reports its
# flags, an Apple Silicon Mac that reports none of the AVX ones, and the Windows
# case where no flag can be read at all.
$pLinuxAvx2 = [pscustomobject]@{ arch = 'AMD64'; name = 'test'; flags = @('avx', 'avx2', 'fma'); detectable = $true; why = 'flags from /proc/cpuinfo' }
$pLinuxAvx512 = [pscustomobject]@{ arch = 'AMD64'; name = 'test'; flags = @('avx', 'avx2', 'fma', 'avx512f'); detectable = $true; why = 'flags from /proc/cpuinfo' }
$pArm = [pscustomobject]@{ arch = 'ARM64'; name = 'test'; flags = @(); detectable = $true; why = 'ARM64 Windows runs x64 code by emulation and has no AVX instructions' }
$pWindows = Get-EaCpuProfile
Assert ($pWindows.flags -notcontains 'fma' -or $pWindows.flags -contains 'avx') 'FMA is never offered without OS-enabled AVX'
Write-Host "  measured CPU: $($pWindows.name), flags=$($pWindows.flags -join ','), detectable=$($pWindows.detectable)"
$pUnknown = [pscustomobject]@{ arch='AMD64'; name='unknown'; flags=@(); detectable=$false; why='probe unavailable' }
$nativeProbe = (Get-Command Get-EaWindowsCpuFlags).ScriptBlock
try {
  function Get-EaWindowsCpuFlags { throw 'simulated denied probe' }
  $unavailable = Get-EaCpuProfile
  if ($pWindows.arch -eq 'AMD64') { Assert (-not $unavailable.detectable) 'failed native probe is not invented support' }
} finally { Set-Item Function:Get-EaWindowsCpuFlags $nativeProbe }

Write-Host '--- 4. what each policy picks'
function Pick($cat2, $prof, $req) { Select-EaBuild $cat2 $prof (Get-EaBuildPolicy $req) }
$p = Pick $full $pLinuxAvx2 ''
Assert ($p.row.id -eq 'avx2') "automatic default chooses verified AVX2: $($p.row.id)"
$p = Pick $full $pWindows ''
$expected = 'x64-regular'
if ($pWindows.detectable) {
  if ($pWindows.flags -contains 'avx') { $expected = 'avx' }
  if ($pWindows.flags -contains 'avx2' -and $pWindows.flags -contains 'fma') { $expected = 'avx2' }
  if ($pWindows.flags -contains 'avx512f' -and $pWindows.flags -contains 'fma') { $expected = 'avx512' }
}
Assert ($p.row.id -eq $expected) "measured Windows CPU selects $expected"
$p = Pick $full $pLinuxAvx2 'best'
Assert ($p.row.id -eq 'avx2') "best on an AVX2 Linux box: $($p.row.id) ($($p.kind))"
$p = Pick $full $pLinuxAvx512 'best'
Assert ($p.row.id -eq 'avx512') "best on an AVX-512 box: $($p.row.id)"
$p = Pick $full $pArm 'best'
Assert ($p.row.id -eq 'x64-regular') "best on ARM64 (no AVX at all): $($p.row.id)"
$p = Pick $full $pUnknown 'best'
Assert ($p.row.id -eq 'x64-regular' -and $p.kind -eq 'portable') 'unknown capabilities always fall back to portable'
$p = Pick $full ([pscustomobject]@{detectable=$true;flags=@('avx','avx2')}) 'best'
Assert ($p.row.id -eq 'avx') 'AVX2 without FMA must not select the AVX2+FMA build'
$p = Pick $full $pLinuxAvx2 'avx2'
Assert ($p.row.id -eq 'avx2' -and $p.kind -eq 'pin') "a typed target pins it: $($p.row.id)"
$p = Pick $full $pLinuxAvx2 'pin:avx512'
Assert ($null -eq $p.row) 'an incompatible pin is refused before installation'
$p = Pick $full $pUnknown 'avx2'
Assert ($null -eq $p.row) 'an unverified accelerated pin is refused'
$one = [pscustomobject]@{default='x64-regular';rows=@($full.rows | Where-Object id -eq 'x64-regular')}
$p = Pick $one $pLinuxAvx2 'best'
Assert ($p.row.id -eq 'x64-regular') 'only a portable build published remains usable'
$noPortable = [pscustomobject]@{default='x64-regular';rows=@($full.rows | Where-Object id -ne 'x64-regular')}
$p = Pick $noPortable $pUnknown 'best'
Assert ($null -eq $p.row) 'missing portable plus unknown capabilities fails closed'
$p = Pick $noPortable $pLinuxAvx2 'portable'
Assert ($null -eq $p.row) 'a missing portable target never silently selects AVX'
$p = Pick $cat $pWindows 'not-a-target'
Assert ($null -eq $p.row) 'an unknown target selects nothing rather than guessing'
Assert ($p.why -match 'x64-regular') "and names what is published: $($p.why)"
$p = Pick (Read-EaBuildText @('default|x64-regular', 'x64-regular|0|10||||||')) $pWindows ''
Assert ($null -eq $p.row -and $p.why -match 'no published build') "an empty catalogue says so: $($p.why)"

Write-Host '--- 5. the policy knob'
Assert ((Get-EaBuildPolicy '').mode -eq 'best') 'no request means best verified support'
Assert ((Get-EaBuildPolicy 'BEST').mode -eq 'best') 'best is case-insensitive'
Assert ((Get-EaBuildPolicy 'portable').mode -eq 'portable') 'portable is explicit'
Assert ((Get-EaBuildPolicy 'avx2').mode -eq 'pin') 'a target name is a pin'
$env:MAPSIM_EA_BUILD = 'avx2'
Assert ((Get-EaBuildPolicy '').pin -eq 'avx2') 'the environment is honoured when nothing was typed'
Assert ((Get-EaBuildPolicy 'best').mode -eq 'best') 'a typed request beats the environment'
$env:MAPSIM_EA_BUILD = ''

Write-Host '--- 6. the terminal is the last word'
$arch = Get-EaRequiredArch "19:51:15.123 ; your CPU architecture does not allow to run the file 'Mapsim_Assistance_Bot.ex5': AVX2 required, you have X64 only"
Assert ($arch -eq 'AVX2') "the required instruction set is read out of the log line ($arch)"
Assert ((Get-EaRequiredArch "19:51:15 ; something else entirely") -eq '') 'an unrelated line names no architecture'
$mql5 = Join-Path $Work 'MQL5'
New-Item -ItemType Directory -Force (Join-Path $mql5 'Logs') | Out-Null
$stamp = (Get-Date).ToString('yyyyMMdd')
$now = (Get-Date).ToString('HH:mm:ss')
"12:00:00.001 ; unrelated line" | Set-Content -Encoding Unicode (Join-Path $mql5 "Logs\$stamp.log")
Assert ($null -eq (Get-EaLoadFault @($mql5))) 'a log without a refusal is no fault'
"$now ; your CPU architecture does not allow to run the file 'Mapsim_Assistance_Bot.ex5': AVX2 required, you have X64 only" |
  Add-Content -Encoding Unicode (Join-Path $mql5 "Logs\$stamp.log")
New-Item -ItemType Directory -Force $ConfigDir | Out-Null
"EA_VERSION=v24.0.48`nEA_TARGET=avx2`nEA_INSTALLED_AT=$([DateTimeOffset]::Now.AddSeconds(-3600).ToUnixTimeSeconds())" |
  Set-Content -Encoding ASCII $EaState
$fault = Get-EaLoadFault @($mql5)
Assert ($fault -and $fault.fresh) 'a refusal written after the install is reported as fresh'
"EA_VERSION=v24.0.48`nEA_TARGET=avx2`nEA_INSTALLED_AT=$([DateTimeOffset]::Now.ToUnixTimeSeconds())" |
  Set-Content -Encoding ASCII $EaState
"f" | Set-Content -Encoding Unicode (Join-Path $mql5 "Logs\$stamp.log")
"00:00:01.001 ; your CPU architecture does not allow to run the file 'Mapsim_Assistance_Bot.ex5': AVX2 required, you have X64 only" |
  Add-Content -Encoding Unicode (Join-Path $mql5 "Logs\$stamp.log")
$fault = Get-EaLoadFault @($mql5)
Assert ($fault -and -not $fault.fresh) 'a refusal from before the install is stale, not a new failure'
Assert ((Get-EaInstalledTarget) -eq 'avx2') "the installed target is read back from the state ($((Get-EaInstalledTarget)))"

Write-Host '--- 6b. verified canonical installation with recoverable backups'
$checked = Resolve-EaBuildFile $RepoDir $reg
Assert ($checked.Length -eq $reg.bytes) 'actual portable file validates before fallback'
$badRow = $reg.PSObject.Copy(); $badRow.sha256 = ('0' * 64)
$refused = $false
try { $null = Resolve-EaBuildFile $RepoDir $badRow } catch { $refused = $true }
Assert $refused 'corrupt fallback digest is refused'
$badRow = $reg.PSObject.Copy(); $badRow.path = '../outside.ex5'
$refused = $false
try { $null = Resolve-EaBuildFile $RepoDir $badRow } catch { $refused = $true }
Assert $refused 'catalogue path traversal is refused'
$experts = Join-Path $mql5 'Experts'
$targetDir = Join-Path $experts $EaSubFolder
New-Item -ItemType Directory -Force (Join-Path $targetDir 'avx512') | Out-Null
Set-Content (Join-Path $targetDir 'avx512\old.ex5') 'old nested'
Set-Content (Join-Path $experts 'Mapsim_Assistance_Bot_legacy.ex5') 'old flat'
Set-Content (Join-Path $experts 'OtherExpert.ex5') 'unrelated'
Install-EaFile $disk $mql5 $reg.sha256 $reg.bytes
$installed = @(Get-ChildItem $targetDir -Recurse -Filter '*.ex5')
Assert ($installed.Count -eq 1 -and $installed[0].Name -eq 'Mapsim_Assistance_Bot.ex5') 'exactly one canonical build remains active'
Assert ((Get-EaFileSha256 $installed[0].FullName) -eq $reg.sha256) 'installed digest is read back'
Assert (Test-Path (Join-Path $experts 'OtherExpert.ex5')) 'unrelated Experts are preserved'
Assert (@(Get-ChildItem (Join-Path $ConfigDir 'ea-backups') -Recurse -Filter '*.ex5').Count -eq 2) 'stale variants are backed up outside Experts'
Install-EaFile $disk $mql5 $reg.sha256 $reg.bytes
Assert (@(Get-ChildItem $targetDir -Recurse -Filter '*.ex5').Count -eq 1) 'repeat install atomically replaces canonical file'
$refused = $false
try { Install-EaFile $disk $mql5 ('0' * 64) $reg.bytes } catch { $refused = $true }
Assert ($refused -and (Get-EaFileSha256 $installed[0].FullName) -eq $reg.sha256) 'rejected source preserves working file'
Set-Content -Encoding Unicode (Join-Path $mql5 "Logs\$stamp.log") "$now ; your CPU architecture does not allow to run the file 'Unrelated.ex5': AVX2 required"
Assert ($null -eq (Get-EaLoadFault @($mql5))) 'another Expert cannot trigger Mapsim fallback'

Write-Host '--- 6c. unattended installation targets only saved terminals'
$script:MapsimLang = 'en'
& {
  $selected = Join-Path $Work 'selected terminal/MQL5'
  $unselected = Join-Path $Work 'new terminal/MQL5'
  New-Item -ItemType Directory -Force $selected, $unselected | Out-Null
  $script:EaReleaseVersion = 'v24.0.47'
  $script:EaReleaseRef = 'a' * 40
  $script:EaCatalogueSha = Get-EaFileSha256 (Join-Path $RepoDir 'Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env')
  $script:DownloadCalls = 0
  $script:MalformedCatalogue = $false
  function Find-Mql5Folders { return @($selected, $unselected) }
  function Get-EaTagDrift { param($Version); return '' }
  function Invoke-WebRequest {
      param($Uri, $OutFile, $TimeoutSec, [switch]$UseBasicParsing)
      Assert ($Uri -eq "https://github.com/$Repo/archive/$($script:EaReleaseRef).zip") 'EA archive is pinned to the resolved commit'
      $script:DownloadCalls++
    }
  function Expand-Archive {
    param($Path, $DestinationPath, [switch]$Force)
    $builds = Join-Path $DestinationPath 'fixture/Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot'
    New-Item -ItemType Directory -Force (Join-Path $builds 'x64-regular'), (Join-Path $DestinationPath 'fixture/Expert/Meta_trader_5/Include') | Out-Null
    Copy-Item -LiteralPath $disk -Destination (Join-Path $builds 'x64-regular/Mapsim_Assistance_Bot.ex5')
    if ($script:MalformedCatalogue) { Set-Content (Join-Path $builds 'targets.env') 'invalid catalogue' }
    else { Copy-Item -LiteralPath (Join-Path $RepoDir 'Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env') -Destination $builds }
  }
  Set-Content -Encoding UTF8 $EaState "EA_VERSION=v24.0.48`nEA_MQL5=$selected"
  Install-Ea 'v24.0.47' -Auto -Build portable
  $destination = Join-Path $selected 'Experts/Mapsim_Assistance_Bot/Mapsim_Assistance_Bot.ex5'
  Assert ((Get-EaFileSha256 $destination) -eq $reg.sha256) 'unattended install updates the saved terminal'
  Assert ((Get-EaInstalledVersion) -eq 'v24.0.47') 'incorrect recorded product version is corrected to actual EA version'
  Assert ((Get-Content $EaState) -contains "EA_CATALOG_SHA=$($script:EaCatalogueSha)") 'installed catalog digest is recorded'
  Assert (-not (Test-Path (Join-Path $unselected 'Experts'))) 'newly discovered unselected terminal stays untouched'
  Assert (@(Get-EaSelectedFolders).Count -eq 1 -and (Get-EaSelectedFolders) -eq $selected) 'selected terminal is read back from installed state'
  $stateHash = (Get-FileHash -LiteralPath $EaState).Hash
  $script:MalformedCatalogue = $true
  $refused = $false
  try { Install-Ea 'v24.0.47' -Auto -Build portable } catch { $refused = $true }
  Assert $refused 'present but malformed catalogue never uses legacy fallback'
  Assert ((Get-EaFileSha256 $destination) -eq $reg.sha256 -and (Get-FileHash -LiteralPath $EaState).Hash -eq $stateHash) 'malformed catalogue preserves installed EA and state'
  Set-Content -Encoding UTF8 $EaState 'EA_VERSION=v24.0.49'
  $before = $script:DownloadCalls
  function Write-MapsimError { param($Text, $Kind) }
  Install-Ea 'v24.0.47' -Auto -Build portable
  Assert ($script:DownloadCalls -eq $before) 'missing saved selection stops before downloading'
}

Write-Host '--- 6d. whole-package preflight and rollback'
& {
  $tx = Join-Path $Work 'transaction'
  New-Item -ItemType Directory -Force $tx | Out-Null
  $ea = Join-Path $tx 'old.ex5'; $dll = Join-Path $tx 'sqlite3.dll'
  $newEa = Join-Path $tx 'new.ex5'; $newDll = Join-Path $tx 'new.dll'
  Set-Content $ea 'old EA'; Set-Content $dll 'old DLL'
  Set-Content $newEa 'new EA'; Set-Content $newDll 'new DLL'
  $eaBefore = Get-EaFileSha256 $ea; $dllBefore = Get-EaFileSha256 $dll
  $lock = [IO.File]::Open($dll, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
  try {
    $refused = $false
    try { Invoke-EaFileTransaction @((New-EaFileOperation $newEa $ea), (New-EaFileOperation $newDll $dll)) } catch { $refused = $true }
    Assert ($refused -and (Get-EaFileSha256 $ea) -eq $eaBefore) 'changed locked DLL prevents ANY EA replacement'
    Invoke-EaFileTransaction @((New-EaFileOperation $newEa $ea), (New-EaFileOperation $dll $dll))
    Assert ((Get-EaFileSha256 $ea) -eq (Get-EaFileSha256 $newEa)) 'identical locked DLL is skipped safely'
  } finally { $lock.Dispose() }
  Set-Content $ea 'old EA'
  $nativeApply = (Get-Command Set-EaTransactionFile).ScriptBlock
  $script:ApplyCount = 0
  function Set-EaTransactionFile($Operation) {
    $script:ApplyCount++
    if ($script:ApplyCount -eq 2) { throw 'Simulated late sharing violation.' }
    & $nativeApply $Operation
  }
  $refused = $false
  try { Invoke-EaFileTransaction @((New-EaFileOperation $newEa $ea), (New-EaFileOperation $newDll $dll)) } catch { $refused = $true }
  Assert ($refused -and (Get-EaFileSha256 $ea) -eq $eaBefore -and (Get-EaFileSha256 $dll) -eq $dllBefore) 'late failure rolls back already replaced files'
  Assert (@(Get-ChildItem $tx -Filter '*.new').Count -eq 0) 'transaction staging files are cleaned'
}

Write-Host '--- 6e. immutable version lookup and same-version build updates'
& {
  function Get-PinnedUrl($Path) { return "https://raw.githubusercontent.com/$Repo/$('b' * 40)/$Path" }
  function Invoke-WebRequest {
    param($Uri, $TimeoutSec, [switch]$UseBasicParsing)
    return @{Content=[IO.File]::ReadAllText((Join-Path $RepoDir 'Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env'))}
  }
  Assert ((Get-EaLatestVersion -Force) -eq 'v24.0.47') 'latest version comes from source catalog, never maximum tag'
  Assert ($script:EaReleaseRef -eq ('b' * 40)) 'catalog lookup captures the immutable commit'
  $script:AutoInstalls = 0
  function Install-Ea { param($Version, [switch]$Auto); $script:AutoInstalls++ }
  function Write-UpdateLog($Message) { }
  Set-Content $EaState "EA_VERSION=v24.0.47`nEA_CATALOG_SHA=outdated"
  Invoke-EaAutoUpdate
  Assert ($script:AutoInstalls -eq 1) 'same code version with changed catalog still installs'
  Set-Content $EaState "EA_VERSION=v24.0.47`nEA_CATALOG_SHA=$($script:EaCatalogueSha)"
  Invoke-EaAutoUpdate
  Assert ($script:AutoInstalls -eq 1) 'matching version and catalog do not reinstall'
  function Invoke-WebRequest { throw 'Offline' }
  Assert (-not (Get-EaLatestVersion -Force)) 'offline forced lookup does not claim stale tag is latest'
  Assert (-not $script:EaReleaseRef) 'failed lookup clears revision identity'
}

Write-Host '--- 6f. the installed build against the installed agent (menu 1.8.0)'
$script:MapsimLang = 'fa'
# Gate 2.3.0 gave "this build cannot open the device key" its own word instead of
# LEASE_TAMPERED, and the dashboard build is now checked against the agent it ships
# beside. What the gate cannot see is the case in front of him: the agent on the
# machine accepts the licence and an older installed build still refuses it. Only the
# menu asks both, so only the menu can say which half has to be updated.
Assert (@($funcs | Where-Object { $_.Name -eq 'Get-LicenseSkew' }).Count -eq 1) 'Get-LicenseSkew is defined once'
Assert (@($funcs | Where-Object { $_.Name -eq 'Get-DashboardAnswer' }).Count -eq 1) 'Get-DashboardAnswer is defined once'
Assert ($menuRaw -match 'Clear-DashboardAnswer') 'a licence action drops the cached build answer'
$skewBody = (@($funcs | Where-Object { $_.Name -eq 'Get-LicenseSkew' }))[0].Extent.Text
Assert ($skewBody -match 'Get-LicenseField \$Answer .ok.') 'the comparison reads the build answer itself'
$licAskBody = (@($funcs | Where-Object { $_.Name -eq 'Show-LicenseStatus' }))[0].Extent.Text
Assert ($licAskBody -match 'Get-LicenseSkew') 'the licence screen prints the disagreement it finds'
$licMenuBody = (@($funcs | Where-Object { $_.Name -eq 'Show-LicenseMenu' }))[0].Extent.Text
Assert ($licMenuBody -match 'Get-DashboardAnswer') 'the Dashboard row asks the installed build, not only the agent'
Assert ($nextBody -match 'KEYSTORE_UNREADABLE') 'the new agent verdict has its own next step'
# Behaviour, on the lines a dashboard build really writes.
$buildAgrees = "status=ACTIVE`nkind=ok`nok=yes`n"
$buildRefuses = "status=LEASE_TAMPERED`nkind=support`nok=no`n"
Assert ((Get-LicenseSkew 'ACTIVE' $buildAgrees) -eq '') 'two agreeing verdicts say nothing'
Assert ((Get-LicenseSkew 'ACTIVE' $buildRefuses) -eq 'LEASE_TAMPERED') 'a build refusing what the agent accepts is reported'
Assert ((Get-LicenseSkew 'GRACE' $buildRefuses) -eq 'LEASE_TAMPERED') 'a licence in grace is a licence the build must open'
Assert ((Get-LicenseSkew 'EXPIRED' $buildRefuses) -eq '') 'both refusing is the licence, not the build'
Assert ((Get-LicenseSkew 'ACTIVE' '') -eq '') 'a build that answers nothing is not contradicted'
Assert ((Get-LicenseSkew 'ACTIVE' "status=ACTIVE`nok=no`n") -eq '') 'the same word on both sides is the agent verdict, not a skew'
foreach ($line in @(
  'the licence agent on this computer accepts this licence but the installed dashboard refuses it.',
  'this build refuses a licence the agent accepts - update it (main menu item 4)',
  'the device key on this computer was sealed by another licence agent build - update the dashboard (main menu item 4), then refresh the licence here (item 4). The serial is active on your account page and nothing is locked'
)) {
  $out = Find-FaText $line
  Assert ($out -match '[\u0600-\u06FF]') "translated: $($line.Substring(0, 38))..."
}

Write-Host '--- 7. the Persian screen says all of it in Persian'
$script:MapsimLang = 'fa'
$lines = @(
  'Invalid Expert build metadata.',
  'Expert source integrity verification failed.',
  'Expert staging verification failed.',
  'Installed Expert read-back failed.',
  'The Expert catalogue is present but invalid; installation refused.',
  'The avx2 build does not match its published size and digest.',
  'Invalid Agent binary filename in manifest.',
  'Agent staging digest mismatch.',
  'Installed Agent digest read-back failed.',
  'Installed Agent version read-back failed.',
  'Agent update failed: Installed Agent version read-back failed.',
  'Dashboard autostart',
  'Agent renewal task',
  'Close and reopen the menu to run the installed update.',
  'Agent update was not applied; the existing standalone version is retained.',
  'The existing Agent renewal task could not be reconciled.',
  'No previously selected MT5 folder is available; select a terminal in the Expert menu.',
  'Invalid terminal selection; nothing was changed.',
  'published builds   : x64-regular, avx2',
  'chosen build       : avx2 (773130 bytes)',
  'portable fallback  : available (773130 bytes)',
  'this machine gets : x64-regular',
  'installed build   : avx2',
  'asked for the avx2 build',
  'the portable build is missing; no accelerated build can substitute for it',
  'no published build has verified support on this machine',
  'the avx512 requirements are not verified on this machine',
  "no published build called 'avx512' (published: x64-regular, avx2)",
  'this CPU reports avx2+fma, and no published build asks for more',
  'ARM64 emulation uses the portable build conservatively',
  'this CPU cannot run the avx2 build - it needs AVX2.',
  'falling back to the portable build (x64-regular) ...',
  'the portable build is installed instead (x64-regular).',
  'MetaTrader refused the avx2 Expert on this machine - installing the portable build of v24.0.48.',
  'the portable build replaces it: open item 9 (Expert Advisor) or run Mapsim_BOT -ExpertBuild portable.',
  'cannot choose an Expert build - the catalogue lists no published build.',
  'the avx2 build is not the file that was published - digest aaa, recorded bbb.',
  'the avx2 build is 773130 bytes, the catalogue recorded 775870.',
  'the catalogue names Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/avx/Mapsim_Assistance_Bot.ex5, which the v24.0.48 package does not contain.',
  'published Expert builds:',
  'the default build runs on every 64-bit CPU',
  'CPU instruction-set detection unavailable; using the portable build',
  'Mapsim_BOT -ExpertBuild best installs the best build with verified CPU support.',
  'this version carries no build catalogue - the packaged Expert is installed as it is.',
  'restart MetaTrader 5 and attach the Expert again.',
  'if MetaTrader still refuses this build, the portable one replaces it on the next run.',
  'this CPU reports no accelerated instruction set, so the portable build is the only one it can run',
  'Expert files in v24.0.46 :'
)
foreach ($l in $lines) {
  $out = Find-FaText $l
  Assert ($out -match '[\u0600-\u06FF]') "translated: $l"
}

Write-Host '--- 8. nothing is translated that the menu no longer says'
# A dictionary entry whose English line no longer exists is a lie waiting to be read:
# someone will check the Persian, find the sentence in the code and it will not be there.
$raw = [IO.File]::ReadAllText($Menu)
Assert ($body -match 'an instruction-set build is published too') 'the portable-installer hint is emitted'
$orphans = @()
foreach ($key in @($script:FaText.Keys)) {
  if ($key -notmatch 'build|Expert|CPU|instruction|terminal') { continue }
  if (([regex]::Matches($raw, [regex]::Escape($key))).Count -lt 2) { $orphans += $key }
}
Assert ($orphans.Count -eq 0) "no build line is translated without being written ($($orphans -join ' | '))"
foreach ($rule in $script:FaRules) {
  if ($rule.p -notmatch 'build|Expert|CPU|instruction|terminal') { continue }
  # The fixed words before the first capture say which line the rule belongs to. If
  # those words appear nowhere else in the file, the rule translates nothing.
  $prefix = [regex]::Match($rule.p.TrimStart('^'), '^[^(\\[]*').Value.Trim()
  if ($prefix.Length -lt 8) { continue }
  $hits = ([regex]::Matches($raw, [regex]::Escape($prefix))).Count
  Assert ($hits -ge 2) "rule writes a real line: '$prefix' ($hits place(s))"
}

Write-Host ''
$env:MAPSIM_EA_BUILD = $originalBuildPolicy
Remove-Item -LiteralPath $Work -Recurse -Force
if ($fails -gt 0) { Write-Host "harness failed: $fails problem(s)." -ForegroundColor Red; exit 1 }
Write-Host 'harness ok: the catalogue, the selector, the terminal read-back and the Persian screen all answer correctly.'
exit 0
