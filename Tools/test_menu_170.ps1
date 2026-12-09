# Offline harness for menu 1.7.0 / 1.7.1: the Expert build catalogue and the
# licence handoff.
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
$Work = Join-Path $env:TEMP 'mapsim-ea-170'
if (Test-Path $Work) { Remove-Item -Recurse -Force $Work }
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
Assert ($versionLine -match "'1\.7\.1'") "menu version is 1.7.1 ($($versionLine.Trim()))"

# The licence handoff. An argument list is not a private channel: every process on
# the machine can read a command line, and Windows copies it into the log of
# process creation, so a bought serial would survive the installation there too.
$handoff = @(Get-Content $Menu | Where-Object { $_.TrimStart() -notmatch '^#' } |
  Where-Object { $_ -match "(activate|refresh).*--serial" })
Assert ($handoff.Count -eq 0) "the serial is never an argument ($($handoff.Count) line(s) left)"
Assert ((Get-Content $Menu -Raw) -match "Invoke-Agent @\('activate'\) -Stdin") 'activate is handed the serial on stdin'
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

Write-Host '--- 2. the catalogue the repository writes'
$cat = Read-EaBuildCatalogue (Join-Path $RepoDir 'Expert\Builds')
Assert ($null -ne $cat) 'targets.env parses'
Assert ($cat.default -eq 'x64-regular') "default target: $($cat.default)"
Assert ($cat.rows.Count -eq 4) "four CPU targets listed ($($cat.rows.Count))"
$reg = @($cat.rows | Where-Object { $_.id -eq 'x64-regular' })[0]
Assert ($reg.present) 'x64-regular is published'
Assert ($reg.bytes -eq 773130) "its size is the packaged file's ($($reg.bytes))"
$disk = Join-Path $RepoDir 'Expert\Builds\x64-regular\Mapsim_Assistance_Bot.ex5'
Assert ((Get-EaFileSha256 $disk) -eq $reg.sha256) 'the digest in the manifest is the digest of the file'
$avx = @($cat.rows | Where-Object { $_.id -eq 'avx2' })[0]
Assert ((-not $avx.present) -and $avx.requires -contains 'avx2') 'avx2 is known, not published, and states its flags'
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
  'x64-regular|1|10||aaaa|700000|Mapsim_Assistance_Bot.ex5|Expert/Builds/x64-regular/Mapsim_Assistance_Bot.ex5',
  'avx|1|20|avx|bbbb|700100|Mapsim_Assistance_Bot.ex5|Expert/Builds/avx/Mapsim_Assistance_Bot.ex5',
  'avx2|1|30|avx2+fma|cccc|700200|Mapsim_Assistance_Bot.ex5|Expert/Builds/avx2/Mapsim_Assistance_Bot.ex5',
  'avx512|1|40|avx512f+fma|dddd|700300|Mapsim_Assistance_Bot.ex5|Expert/Builds/avx512/Mapsim_Assistance_Bot.ex5'
)
Assert (@($full.rows | Where-Object { $_.present }).Count -eq 4) 'all four builds are seen as published'

# The machine profiles the selector may be handed: a Linux box that reports its
# flags, an Apple Silicon Mac that reports none of the AVX ones, and the Windows
# case where no flag can be read at all.
$pLinuxAvx2 = [pscustomobject]@{ arch = 'AMD64'; name = 'test'; flags = @('avx', 'avx2', 'fma'); detectable = $true; why = 'flags from /proc/cpuinfo' }
$pLinuxAvx512 = [pscustomobject]@{ arch = 'AMD64'; name = 'test'; flags = @('avx', 'avx2', 'fma', 'avx512f'); detectable = $true; why = 'flags from /proc/cpuinfo' }
$pArm = [pscustomobject]@{ arch = 'ARM64'; name = 'test'; flags = @(); detectable = $true; why = 'ARM64 Windows runs x64 code by emulation and has no AVX instructions' }
$pWindows = Get-EaCpuProfile
Assert ($pWindows.detectable -eq $false) 'this Windows machine reports no CPU flags - and the menu knows it'
Assert ($pWindows.arch -eq $env:PROCESSOR_ARCHITECTURE) "architecture read from the environment ($($pWindows.arch))"

Write-Host '--- 4. what each policy picks'
function Pick($cat2, $prof, $req) { Select-EaBuild $cat2 $prof (Get-EaBuildPolicy $req) }
$p = Pick $full $pWindows ''
Assert ($p.row.id -eq 'x64-regular') "default on Windows: $($p.row.id) ($($p.kind))"
$p = Pick $full $pLinuxAvx2 'best'
Assert ($p.row.id -eq 'avx2') "best on an AVX2 Linux box: $($p.row.id) ($($p.kind))"
$p = Pick $full $pLinuxAvx512 'best'
Assert ($p.row.id -eq 'avx512') "best on an AVX-512 box: $($p.row.id)"
$p = Pick $full $pArm 'best'
Assert ($p.row.id -eq 'x64-regular') "best on ARM64 (no AVX at all): $($p.row.id)"
$p = Pick $full $pWindows 'best'
Assert ($p.row.id -eq 'avx512' -and $p.kind -eq 'best-unverified') "best asked for on Windows: $($p.row.id), flagged unverified ($($p.kind))"
$p = Pick $full $pLinuxAvx2 'avx2'
Assert ($p.row.id -eq 'avx2' -and $p.kind -eq 'pin') "a typed target pins it: $($p.row.id)"
$p = Pick $full $pLinuxAvx2 'pin:avx512'
Assert ($p.row.id -eq 'avx512') 'pin: syntax works'
$p = Pick $cat $pLinuxAvx2 'best'
Assert ($p.row.id -eq 'x64-regular') "with only one build published, best still lands on it: $($p.row.id)"
$p = Pick $cat $pWindows 'not-a-target'
Assert ($null -eq $p.row) 'an unknown target selects nothing rather than guessing'
Assert ($p.why -match 'x64-regular') "and names what is published: $($p.why)"
$p = Pick (Read-EaBuildText @('default|x64-regular', 'x64-regular|0|10||||||')) $pWindows ''
Assert ($null -eq $p.row -and $p.why -match 'no published build') "an empty catalogue says so: $($p.why)"

Write-Host '--- 5. the policy knob'
Assert ((Get-EaBuildPolicy '').mode -eq 'portable') 'no request means portable'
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
"$now ; your CPU architecture does not allow to run the file 'x.ex5': AVX2 required, you have X64 only" |
  Add-Content -Encoding Unicode (Join-Path $mql5 "Logs\$stamp.log")
New-Item -ItemType Directory -Force $ConfigDir | Out-Null
"EA_VERSION=v24.0.48`nEA_TARGET=avx2`nEA_INSTALLED_AT=$([DateTimeOffset]::Now.AddSeconds(-3600).ToUnixTimeSeconds())" |
  Set-Content -Encoding ASCII $EaState
$fault = Get-EaLoadFault @($mql5)
Assert ($fault -and $fault.fresh) 'a refusal written after the install is reported as fresh'
"EA_VERSION=v24.0.48`nEA_TARGET=avx2`nEA_INSTALLED_AT=$([DateTimeOffset]::Now.ToUnixTimeSeconds())" |
  Set-Content -Encoding ASCII $EaState
"f" | Set-Content -Encoding Unicode (Join-Path $mql5 "Logs\$stamp.log")
"00:00:01.001 ; your CPU architecture does not allow to run the file 'x.ex5': AVX2 required, you have X64 only" |
  Add-Content -Encoding Unicode (Join-Path $mql5 "Logs\$stamp.log")
$fault = Get-EaLoadFault @($mql5)
Assert ($fault -and -not $fault.fresh) 'a refusal from before the install is stale, not a new failure'
Assert ((Get-EaInstalledTarget) -eq 'avx2') "the installed target is read back from the state ($((Get-EaInstalledTarget)))"

Write-Host '--- 7. the Persian screen says all of it in Persian'
$lines = @(
  'published builds   : x64-regular, avx2',
  'chosen build       : avx2 (773130 bytes)',
  'portable fallback  : available (773130 bytes)',
  'this machine gets : x64-regular',
  'installed build   : avx2',
  'asked for the avx2 build',
  'no x64-regular build is published, so the most portable one available (avx2) was taken',
  "no published build called 'avx512' (published: x64-regular, avx2)",
  'this CPU reports avx2+fma, and no published build asks for more',
  "Windows reports no CPU instruction flags to a script; the most specific published build (avx2) was tried and MetaTrader's log decides",
  'ARM64 Windows runs x64 code by emulation and has no AVX instructions; the most specific published build (avx512) was tried and MetaTrader''s log decides',
  'this CPU cannot run the avx2 build - it needs AVX2.',
  'falling back to the portable build (x64-regular) ...',
  'the portable build is installed instead (x64-regular).',
  'MetaTrader refused the avx2 Expert on this machine - installing the portable build of v24.0.48.',
  'the portable build replaces it: open item 9 (Expert Advisor) or run Mapsim_BOT -ExpertBuild portable.',
  'cannot choose an Expert build - the catalogue lists no published build.',
  'the avx2 build is not the file that was published - digest aaa, recorded bbb.',
  'the avx2 build is 773130 bytes, the catalogue recorded 775870.',
  'the catalogue names Expert/Builds/avx/Mapsim_Assistance_Bot.ex5, which the v24.0.48 package does not contain.',
  'published Expert builds:',
  'the default build runs on every 64-bit CPU',
  'Windows cannot read the CPU instruction flags, so the portable build is the default here.',
  'Mapsim_BOT -ExpertBuild best installs the most capable build MetaTrader has published.',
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
if ($fails -gt 0) { Write-Host "harness failed: $fails problem(s)." -ForegroundColor Red; exit 1 }
Write-Host 'harness ok: the catalogue, the selector, the terminal read-back and the Persian screen all answer correctly.'
exit 0
