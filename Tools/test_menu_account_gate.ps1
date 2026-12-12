# Account-gate regression tests for the licence menu (1.9.0).
#
# Nothing here touches an installed licence, a scheduled task, the network or a real
# Agent: the menu's own functions are lifted out of the file by name and run against
# recorded mocks, exactly the way Tools/test_menu_agent.ps1 does for the upgrade path.
# What this file owns is the promise the gate was built for - B-125: a customer whose
# licence names no trading account is told so, in one sentence, and is never sent to
# support for something his own account page fixes; S7.2: the account is agreed before
# the serial is spent; S7.4: a refused activation still leaves the hourly check behind;
# B-130: code 14 borrows its sentence from the Agent's own token, never from the number,
# so a refusal that came back from the licence server is never reported as a stop on this
# machine. The mocks honour Invoke-Agent's -Capture on purpose: a call site that forgets
# it must read an empty stream here, exactly like it would at the customer's keyboard.
param(
  [string]$Menu = (Join-Path $PSScriptRoot '../Dashboard_Release/mapsim-menu.ps1'),
  [string]$Sh = (Join-Path $PSScriptRoot '../Dashboard_Release/mapsim-menu.sh')
)
$ErrorActionPreference = 'Stop'
$parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($Menu, [ref]$null, [ref]$parseErrors)
if ($parseErrors.Count) { throw 'Menu parse failed.' }
$functions = $ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] }, $true)

# The palette and the frame glyphs are not lifted: the harness reads plain text.
$Cyan = ''; $NoColor = ''; $Yellow = ''; $White = ''; $Magenta = ''; $Green = ''; $Red = ''
$BoxH = '-'; $BoxV = '|'; $BoxTL = '+'; $BoxTR = '+'; $BoxBL = '+'; $BoxBR = '+'; $BoxL = '+'; $BoxR = '+'
$AgentLeaseFile = 'lease.json'
$script:GuiHost = $true        # plain layout: a captured row is the whole sentence, not a clamped cell
$script:MapsimLang = 'en'

$fails = 0
function Say([string]$Text) { $Host.UI.WriteLine($Text) }
function Assert([bool]$Ok, [string]$Message) {
  if ($Ok) { Say "ok: $Message" } else { $script:fails++; Say "FAIL: $Message" }
}

foreach ($name in @('Find-FaText', 'Find-FaTextDepth', 'ConvertFrom-MenuAnswer', 'Test-PlainUi',
                   'Read-Default', 'Get-TagText', 'Get-TagColor', 'Ui-Top', 'Ui-Sep', 'Ui-Bottom',
                   'Ui-Row', 'Ui-Status', 'Write-Hint', 'Write-Tag', 'Get-AgentEvidence',
                   'Invoke-AgentSilent', 'Get-AccountStateNote', 'Add-AccountRows',
                   'Show-AccountEvidence', 'Read-AgentBroker', 'Read-AgentAccount',
                   'Get-AgentError', 'Write-AccountGateNote', 'Activate-Agent',
                   'Update-AgentLease', 'Remove-AgentLease')) {
  $found = @($functions | Where-Object Name -eq $name)
  if ($found.Count -ne 1) { throw "Expected exactly one $name in the menu, found $($found.Count)." }
  Invoke-Expression $found[0].Extent.Text
}
# The two Persian dictionaries are assigned at script scope, so they are loaded the same way.
foreach ($var in @('$script:FaText', '$script:FaRules')) {
  $node = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] }, $true) |
            Where-Object { $_.Left.Extent.Text -eq $var })
  if ($node.Count -ne 1) { throw "Expected exactly one $var assignment in the menu." }
  Invoke-Expression $node[0].Extent.Text
}

# ---------------------------------------------------------------- mocks (nothing real)
function Write-GuiRule { }
function Write-Host {
  [CmdletBinding()]
  param([Parameter(Position = 0, ValueFromRemainingArguments = $true)][object[]]$Object,
        [switch]$NoNewline, [object]$Separator,
        [System.ConsoleColor]$ForegroundColor, [System.ConsoleColor]$BackgroundColor)
  foreach ($item in $Object) { $script:Events += ('line|' + [string]$item) }
}
# The real one paints the Mapsim banner and then the same sentence; the banner is
# presentation and belongs to test_menu_170.ps1, so only the sentence is recorded.
function Write-MapsimError([string]$Text, [string]$Kind = 'FAIL', [switch]$Composed) {
  if ([string]::IsNullOrWhiteSpace($Text)) { return }
  $script:Events += ('line|' + $Text)
}
function Read-Host {
  [CmdletBinding()]
  param([Parameter(Position = 0)][object]$Prompt, [switch]$AsSecureString, [switch]$MaskInput)
  $key = [string]$Prompt
  $script:Events += ('prompt|' + $key)
  if ($script:Answers.ContainsKey($key)) { return (ConvertFrom-MenuAnswer ([string]$script:Answers[$key])) }
  return ''
}
function Test-Path { param([Parameter(Position = 0)][string]$Path, [switch]$LiteralPath) return [bool]$script:LeaseExists }
function Install-Agent([switch]$Force) { $script:Events += 'install'; return $true }
function Get-AgentLauncher([switch]$Quiet) { return @{ File = (Join-Path $PSHOME 'powershell.exe'); Args = $script:LauncherArgs } }
function Invoke-Agent([string[]]$Arguments, [switch]$Capture, [string]$Stdin) {
  $script:AgentCalls += , @{ Args = @($Arguments); Stdin = $Stdin }
  $script:Events += ('agent|' + (@($Arguments) -join ' '))
  # The real one clears the cache on every call and keeps the answer only when -Capture was
  # asked for, so a call site that forgot it reads an empty stream here exactly like it would
  # on a customer's machine. B-130 is only covered while these two lines stay true.
  $script:AgentOutput = ''
  if ($Capture) { $script:AgentOutput = $script:StreamText }
  return [int]$script:AgentCode
}
function Get-AgentFields { return $script:StatusFields }
function Sync-AgentTask([switch]$Quiet, [switch]$ExistingOnly) { $script:Events += 'task'; return $true }
function Register-AgentTerminal([string]$Target) { $script:Events += 'terminal'; return $true }
function Protect-DeviceIdentity([scriptblock]$Action) { & $Action }

function Start-Scenario {
  param([string]$Evidence, [hashtable]$Answers = @{}, [int]$Code = 0, [bool]$Lease = $true,
         [hashtable]$Status = @{ status = 'ACTIVE'; terminals = '1'; licences = '1' },
         [string]$Stream = '', [string]$Error = '', [switch]$Broken)
  $script:Events = @(); $script:AgentCalls = @(); $script:LeaseExists = $Lease
  $script:StatusFields = $Status; $script:AgentCode = $Code; $script:AgentOutput = ''
  # What a call site keeps with -Capture. The evidence block is what an Agent that did not
  # refuse prints, so it is the default; a scenario that means to answer code 14 passes the
  # Agent's own token instead, because that token is the whole of B-130.
  if ($Error) { $script:StreamText = Agent-Stream $Error }
  elseif ($Stream) { $script:StreamText = $Stream }
  else { $script:StreamText = $Evidence }
  $script:Answers = @{}
  foreach ($k in $Answers.Keys) { $script:Answers[$k] = $Answers[$k] }
  $script:Answers['licence serial (MAPSIM-XXXX-XXXX-XXXX-XXXX)'] = $script:Serial
  Set-Content -LiteralPath $script:EvidenceFile -Value $Evidence -Encoding ASCII
  $script:EvidenceText = $Evidence
  # The evidence really is a child process: Invoke-AgentSilent is not stubbed, because the
  # property worth testing is that a stream the Agent exits non-zero on still comes back as
  # data instead of aborting the menu.
  if ($Broken) { $script:LauncherArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:BrokenFile) }
  else { $script:LauncherArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:ReaderFile) }
}
function Get-Lines { return @($script:Events | Where-Object { $_.StartsWith('line|') } | ForEach-Object { $_.Substring(5) }) }
function Has-Line([string]$Needle) {
  return (@(Get-Lines | Where-Object { $_.IndexOf($Needle, [StringComparison]::Ordinal) -ge 0 }).Count -gt 0)
}
function Index-Where([scriptblock]$Test) {
  for ($i = 0; $i -lt $script:Events.Count; $i++) { if (& $Test $script:Events[$i]) { return $i } }
  return -1
}
function Index-Of-Line([string]$Needle) {
  return (Index-Where { param($e) $e.StartsWith('line|') -and $e.IndexOf($Needle, [StringComparison]::Ordinal) -ge 0 })
}
function Index-Of-Prompt([string]$Needle) {
  return (Index-Where { param($e) $e.StartsWith('prompt|') -and $e.IndexOf($Needle, [StringComparison]::Ordinal) -ge 0 })
}
function Index-Of-Agent { return (Index-Where { param($e) $e.StartsWith('agent|') }) }
function Has-Task { return ((Index-Where { param($e) $e -eq 'task' }) -ge 0) }
function Activate-Args { if ($script:AgentCalls.Count -eq 0) { return '' }; return (@($script:AgentCalls[0].Args) -join ' ') }
function Agent-Stream([string]$Token) {
  # The shape of an Agent answer that ends on a refusal: the token, its sentence, and the
  # fields a real stream carries anyway.
  $lines = @()
  if ($Token) { $lines += "error=$Token" }
  $lines += 'message=the account shown is not the one this licence will trade on'
  $lines += 'status=ACTIVE'
  return ($lines -join "`r`n")
}

$Work = Join-Path $env:TEMP ('mapsim-gate-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $Work | Out-Null
$script:EvidenceFile = Join-Path $Work 'evidence.txt'
$script:ReaderFile = Join-Path $Work 'read-evidence.ps1'
$script:BrokenFile = Join-Path $Work 'broken.ps1'
$script:Serial = 'MAPSIM-TEST-0001-0002-0003'
Set-Content -LiteralPath $script:ReaderFile -Encoding ASCII ("Get-Content -LiteralPath '$script:EvidenceFile'")
Set-Content -LiteralPath $script:BrokenFile -Encoding ASCII @(
  'Write-Error "the account evidence could not be read"',
  "'account_state=invalid'",
  'exit 1'
)

$evDetected = @(
  'account_state=detected', 'account_login=8000123', 'account_broker=XOpenDemo',
  'account_age=42', 'account_note=', 'lease_account=8000123', 'gate_signed=1'
) -join "`r`n"
$evAmbiguous = @(
  'account_state=ambiguous', 'account_login=', 'account_broker=', 'account_age=-1',
  'account_note=', 'lease_account=-', 'gate_signed=-',
  'account_candidate=1|C:\MT5-First\MQL5|8000123|12|fresh',
  'account_candidate=2|C:\MT5-Second\MQL5|9004321|60|stale'
) -join "`r`n"
$evMissing = @(
  'account_state=missing', 'account_login=', 'account_broker=', 'account_age=-1',
  'account_note=', 'lease_account=-', 'gate_signed=-'
) -join "`r`n"

try {
  # ---------------------------------------------------------------- S7.2: agree first, spend second
  Start-Scenario -Evidence $evDetected -Code 0
  Activate-Agent
  Assert (Has-Line 'Detected account: [ OK ] 8000123 (detected)') 'the detected account is shown as the Agent words it'
  Assert (Has-Line 'Licence account: 8000123') 'the account the licence is registered for is shown as its own row'
  Assert (Has-Line 'Account rule: this lease carries the account binding') 'the signed gate flag is read out loud'
  $asked = Index-Of-Prompt 'this licence will be bound to account 8000123 - is that correct?'
  Assert ($asked -ge 0) 'activation asks for agreement before anything is sent'
  Assert ($asked -lt (Index-Of-Agent)) 'the agreement is asked before the serial is spent'
  Assert ($script:AgentCalls.Count -eq 1) 'exactly one Agent call carries the consequence'
  Assert ((Activate-Args) -eq 'activate --yes') 'agreeing with the detection adds no credential argument'
  Assert ($script:AgentCalls[0].Stdin -eq $script:Serial) 'the serial reaches the Agent on stdin'
  $leaks = @($script:Events | Where-Object { $_.IndexOf($script:Serial, [StringComparison]::Ordinal) -ge 0 })
  Assert ($leaks.Count -eq 0) 'the serial never appears in a prompt, an argument or a printed line'
  Assert (Has-Line 'the licence is verified on this machine and 1 MetaTrader folder(s) receive it.') 'a real success is read back, not assumed from exit zero'
  Assert (Has-Task) 'a successful activation reconciles the hourly check'

  # A decline is the end of it: the licence server is never contacted at all.
  Start-Scenario -Evidence $evDetected -Code 0 -Answers @{
    'this licence will be bound to account 8000123 - is that correct? (y/n) [y]' = 'n'
    'the account number to use instead (Enter = stop, nothing is sent)' = ''
  }
  Activate-Agent
  Assert (Has-Line 'nothing was sent to the licence server - the licence was not changed.') 'declining the agreement says plainly that nothing was sent'
  Assert ($script:AgentCalls.Count -eq 0) 'a declined agreement spends no serial'
  # Deliberate, not an oversight: an agreement declined here also stores no serial, so an
  # hourly retry would have nothing to work on. S7.4 is about the refusal the server issues.
  Assert (-not (Has-Task)) 'stopping before the serial installs no schedule behind the customer'

  # ---------------------------------------------------------------- B-125: six answers, six sentences
  foreach ($code in @(14, 17, 18, 19)) {
    Start-Scenario -Evidence $evDetected -Code $code
    Activate-Agent
    Assert (Has-Task) "code $code still leaves the hourly check in place (S7.4)"
    Assert (-not (Has-Line 'the serial was accepted by the licence server.')) "code $code prints no false success"
    Assert (-not (Has-Line 'belongs to another machine')) "code $code is never described as a device problem"
  }
  Start-Scenario -Evidence $evDetected -Code 17
  Activate-Agent
  Assert (Has-Line 'this licence has no trading account on record, so the server will not sign a lease that can open new trades.') '17 names the missing account as the reason'
  Assert (Has-Line 'register the account on your MAPSIM account page, then refresh it here (item 4)') '17 gives the self-service step'
  Assert (Has-Line 'nothing was spent and nothing was locked') '17 says the licence itself is untouched'
  Start-Scenario -Evidence $evDetected -Code 18
  Activate-Agent
  Assert (Has-Line 'the account this licence is bound to is not the one this MetaTrader is running on.') '18 says account mismatch, in those words'
  Assert (Has-Line 'this is not a device problem, so there is nothing for support to move.') '18 sends nobody to support for a move'
  Assert (Has-Line 'The current lease keeps working until its own expiry.') '18 leaves an existing position alone (I-3)'
  Start-Scenario -Evidence $evDetected -Code 19
  Activate-Agent
  Assert (Has-Line 'two MetaTrader folders on this machine report different accounts, so nothing could be chosen safely.') '19 blames the folder list, not the licence'
  Assert (Has-Line 'register the folder you trade on (item 3), or run the account evidence (item 10) and pick one of them.') '19 offers the two ways out'
  Start-Scenario -Evidence $evDetected -Code 16
  Activate-Agent
  Assert (Has-Line 'this licence belongs to another machine - ask support to move it.') '16 keeps the device sentence to itself'
  Assert (-not (Has-Line 'no trading account on record')) '16 does not borrow the account wording'

  # The single writer of those sentences, and what it refuses to write. B-130 splits code 14
  # in two, so four exit codes now answer with five different sentences.
  $spoken = @()
  foreach ($probe in @( @(14, 'ACCOUNT_DECLINED'), @(14, 'HTTP_422'), @(17, ''), @(18, ''), @(19, '') )) {
    $script:Events = @()
    $script:AgentOutput = Agent-Stream ([string]$probe[1])
    Assert (Write-AccountGateNote ([int]$probe[0])) "code $($probe[0]) is answered by the gate note"
    # The [FAIL] tag belongs to Write-Tag, not to the sentence, and the shell menu has no tag.
    $spoken += @( @(Get-Lines | Where-Object { $_.Trim().Length -gt 0 })[0] -replace '^\s*\[[ A-Z]+\]\s*', '' )
  }
  Assert (($spoken | Select-Object -Unique).Count -eq 5) 'the five account answers are five different sentences'
  foreach ($code in @(0, 13, 16, 20)) {
    $script:Events = @()
    Assert (-not (Write-AccountGateNote $code)) "code $code is left to the caller's own wording"
  }

  # ---------------------------------------------------------------- B-130: code 14 is two stories
  # The Agent reaches EXIT_REJECT from four stops that never open a socket and from refusals
  # that only exist because the server answered. The menu has to know which one it is describing
  # - a customer told nothing was sent after a server refusal goes looking in the wrong place.
  # The only honest source is the token the Agent printed, so that is what is varied here.
  foreach ($token in @('ACCOUNT_DECLINED', 'ACCOUNT_INVALID', 'TERMINAL_NOT_FOUND', 'BAD_CONFIG')) {
    $script:Events = @(); $script:AgentOutput = Agent-Stream $token
    $null = Write-AccountGateNote 14
    Assert (Has-Line 'activation stopped on this machine - nothing was sent to the licence server.') "code 14 after $token still says this machine stopped"
    Assert (-not (Has-Line 'the licence server refused this request')) "code 14 after $token does not blame the server"
  }
  foreach ($token in @('HTTP_401', 'HTTP_422', 'HTTP_400', 'NO_LEASE', 'LEASE_TOO_LARGE')) {
    $script:Events = @(); $script:AgentOutput = Agent-Stream $token
    $null = Write-AccountGateNote 14
    Assert (Has-Line 'the licence server refused this request - no lease was written on this machine.') "code 14 after $token is not called a local stop"
    Assert (-not (Has-Line 'nothing was sent to the licence server.')) "code 14 after $token never claims nothing was sent"
  }
  $script:Events = @(); $script:AgentOutput = ''
  $null = Write-AccountGateNote 14
  Assert (-not (Has-Line 'nothing was sent to the licence server.')) 'a code 14 that names no token still refuses to claim nothing was sent'

  # The reader itself: a branch is only as good as the token it can find.
  Assert ((Get-AgentError "error=account_declined`r`nmessage=x") -eq 'ACCOUNT_DECLINED') 'a lower case token is read as the code the Agent means'
  Assert ((Get-AgentError "lease=1`r`nerror=no_lease") -eq 'NO_LEASE') 'the token is found after other fields'
  Assert ((Get-AgentError "error=NO_LEASE`r`nerror=OTHER") -eq 'NO_LEASE') 'the first token wins, the way the message reader works'
  Assert ((Get-AgentError 'status=ACTIVE') -eq '') 'a stream with no token reads as no token'
  Assert ((Get-AgentError '') -eq '') 'an empty stream is not a code'

  # And through the real call sites, because the reader is worthless if the menu never keeps
  # the answer it reads. Invoke-Agent clears the cache on every call.
  Start-Scenario -Evidence $evDetected -Code 14 -Error 'HTTP_401'
  Activate-Agent
  Assert (Has-Line 'the licence server refused this request - no lease was written on this machine.') 'activation reads the token out of the answer it was given'
  Start-Scenario -Evidence $evDetected -Code 14 -Error 'ACCOUNT_DECLINED'
  Activate-Agent
  Assert (Has-Line 'activation stopped on this machine - nothing was sent to the licence server.') 'activation still says nothing was sent when the Agent stopped itself'
  Start-Scenario -Evidence '' -Code 14 -Error 'NO_LEASE'
  Update-AgentLease
  Assert (Has-Line 'the licence server refused this request - no lease was written on this machine.') 'refresh answers code 14 the same way activation does'

  $rawMenu = Get-Content -LiteralPath $Menu -Raw
  $gateCalls = @([regex]::Matches($rawMenu, 'Invoke-Agent[^\r\n]*') | ForEach-Object { $_.Value } |
                 Where-Object { $_ -match 'refresh|Stdin\s+\$serial' })
  Assert ($gateCalls.Count -eq 3) "three menu calls can reach the gate note ($($gateCalls.Count) found)"
  $blind = @($gateCalls | Where-Object { $_ -notmatch '-Capture' })
  Assert ($blind.Count -eq 0) "every one of them keeps the answer so the token can be read ($($blind.Count) without -Capture)"

  # ---------------------------------------------------------------- manual entry (the owner's choice)
  Start-Scenario -Evidence $evAmbiguous -Code 0 -Answers @{
    'folder number from the list above, or the account number (Enter = stop)' = '2'
  }
  Activate-Agent
  Assert ((Activate-Args) -eq 'activate --yes --terminal C:\MT5-Second\MQL5') 'an ambiguous machine activates against the folder the customer named'
  Assert ((Activate-Args) -notmatch '--login') 'a named folder is not overridden by a guessed number'
  Start-Scenario -Evidence $evAmbiguous -Code 0 -Answers @{
    'folder number from the list above, or the account number (Enter = stop)' = '9004321'
    'broker / server name as MetaTrader shows it (Enter = skip)' = 'XOpen-Live'
  }
  Activate-Agent
  Assert ((Activate-Args) -eq 'activate --yes --login 9004321 --broker XOpen-Live') 'a typed account is sent together with its broker'
  Start-Scenario -Evidence $evAmbiguous -Code 0 -Answers @{
    'folder number from the list above, or the account number (Enter = stop)' = '7'
  }
  Activate-Agent
  Assert (Has-Line 'that is neither a folder number from the list nor an account number - nothing was chosen.') 'an answer that is neither is refused by name, not guessed at'
  Assert ($script:AgentCalls.Count -eq 0) 'a folder number that is not on the list sends nothing'
  Start-Scenario -Evidence $evAmbiguous -Code 0 -Answers @{
    'folder number from the list above, or the account number (Enter = stop)' = ''
  }
  Activate-Agent
  Assert ($script:AgentCalls.Count -eq 0) 'pressing Enter on the ambiguous list stops instead of picking for him'

  # Nothing detected is not a refusal by this menu: the server decides (S6.1).
  Start-Scenario -Evidence $evMissing -Code 17
  Activate-Agent
  Assert (Has-Line 'no registered folder has written an account file yet') 'a silent folder list is explained, not printed as a state word'
  Assert (Has-Line 'the licence is kept on this machine; the hourly check will activate it as soon as the account is registered.') 'declining manual entry says what will happen next'
  Assert ((Activate-Args) -eq 'activate --yes') 'the menu does not block a licence the server may well accept'
  Start-Scenario -Evidence $evMissing -Code 17 -Answers @{
    'no account was detected on this machine - type the account number yourself? (y/n) [n]' = 'y'
    'trading account number as MetaTrader shows it' = '777001'
    'broker / server name as MetaTrader shows it (Enter = skip)' = 'AtlasMarkets'
  }
  Activate-Agent
  Assert ((Activate-Args) -eq 'activate --yes --login 777001 --broker AtlasMarkets') 'a hand-typed account is sent exactly as it was entered'
  Start-Scenario -Evidence $evMissing -Code 17 -Broken
  Activate-Agent
  Assert (Has-Line 'the account evidence here could not be read') 'an Agent that cannot answer still gets a sentence, not a stack'
  Assert ($script:AgentCalls.Count -eq 1) 'a broken evidence stream does not abort the activation'

  # ---------------------------------------------------------------- refresh keeps the same words
  Start-Scenario -Evidence '' -Code 17
  Update-AgentLease
  Assert (Has-Line 'this licence has no trading account on record, so the server will not sign a lease that can open new trades.') 'refresh answers with the same sentence as activation'
  Assert (Has-Line 'nothing was lost: fix the account and refresh again (item 4) - the serial is not asked for a second time.') 'a refused refresh says the serial survived (B-124)'
  Assert (Has-Task) 'a refused refresh keeps the retry schedule'
  Start-Scenario -Evidence '' -Code 20
  Update-AgentLease
  Assert (Has-Line 'refresh failed (code 20).') 'an unknown code still reaches the default branch'
  Assert (-not (Has-Line 'no trading account on record')) 'an unknown code is not dressed up as an account refusal'

  # ---------------------------------------------------------------- the rows themselves
  Start-Scenario -Evidence ''
  $script:Events = @()
  Add-AccountRows (Get-AgentEvidence ("lease_account=111222`r`naccount_login=333444`r`naccount_state=detected" +
    "`r`naccount_broker=X`r`naccount_age=8`r`nlicences=3`r`nrefusal=ACCOUNT_MISMATCH`r`nrefusal_message=the account on this licence is not the one here"))
  Assert (Has-Line 'Licence account: 111222') 'the registered account keeps its own row'
  $detectedLine = @(Get-Lines | Where-Object { $_.IndexOf('Detected account', [StringComparison]::Ordinal) -ge 0 }) -join ' || '
  Assert (Has-Line 'Detected account: [ OK ] 333444 (detected)') "the detected account keeps its own row [$detectedLine]"
  Assert (Has-Line '3 licences are stored on this machine') 'the licence count is a count, never a serial'
  Assert (Has-Line 'Last refusal: [FAIL] ACCOUNT_MISMATCH') 'the stored refusal outlives the process that received it'
  Assert (Has-Line 'Refusal note: the account on this licence is not the one here') 'the server sentence is kept next to its own code'
  $script:Events = @()
  Add-AccountRows (Get-AgentEvidence 'account_state=unknown')
  Assert (Has-Line 'Licence account: [WARN] not bound yet - this licence names no trading account') 'an unbound licence is never shown as bound'

  # English console mode clamps a cell to the 79-column frame, so a gate sentence has to fit it.
  $script:GuiHost = $false
  $script:Events = @()
  foreach ($state in @('detected', 'stale', 'missing', 'ambiguous', 'unknown', 'invalid')) {
    Add-AccountRows (Get-AgentEvidence "account_state=$state`r`nlease_account=-")
  }
  $clamped = @(Get-Lines | Where-Object { $_.IndexOf('...', [StringComparison]::Ordinal) -ge 0 })
  $script:GuiHost = $true
  Assert ($clamped.Count -eq 0) "no account row is cut off by the frame ($($clamped.Count) clamped line(s))"

  # ---------------------------------------------------------------- removal says how much it takes
  Start-Scenario -Evidence '' -Status @{ status = 'ACTIVE'; terminals = '2'; licences = '3' }
  Remove-AgentLease
  $warned = Index-Of-Line '3 licences are stored on this machine - removing the licence clears all of them.'
  $asked = Index-Of-Prompt 'remove the licence from this machine?'
  Assert ($warned -ge 0) 'a machine holding several licences says so before it is wiped'
  Assert ($warned -lt $asked) 'the count is printed before the yes/no question is asked'
  Assert ($script:AgentCalls.Count -eq 0) 'the default answer to removal is no'
  Start-Scenario -Evidence '' -Status @{ status = 'ACTIVE'; terminals = '1'; licences = '1' }
  Remove-AgentLease
  Assert (-not (Has-Line 'licences are stored on this machine')) 'a single licence is not announced as a pile'

  # ---------------------------------------------------------------- the Persian layer is not a claim
  $faProbe = '[' + [char]0x0600 + '-' + [char]0x06FF + ']'
  $script:MapsimLang = 'fa'
  $missing = @(); $checked = 0
  foreach ($name in @('Write-AccountGateNote', 'Add-AccountRows', 'Get-AccountStateNote',
                      'Read-AgentBroker', 'Read-AgentAccount', 'Show-AccountEvidence')) {
    $fn = @($functions | Where-Object Name -eq $name)[0]
    # Single-quoted sentences only: an expandable string carries $login or $held and is
    # translated by a FaRules pattern instead, and those are checked by name below.
    foreach ($lit in $fn.FindAll({ param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] }, $true)) {
      $t = [string]$lit.Value
      if ($t.Length -lt 26) { continue }
      if ($t -notmatch '[A-Za-z]') { continue }
      if ($t -match '[\\{}$]') { continue }
      if ($t -notmatch '\s\S+\s\S+\s') { continue }
      $checked++
      if ((Find-FaText $t) -notmatch $faProbe) { $missing += "$name : $t" }
    }
  }
  foreach ($t in @('this machine now checks the licence every hour by itself.',
                   'automatic refresh is not installed on this machine - item 7 turns it on.',
                   'nothing was lost: fix the account and refresh again (item 4) - the serial is not asked for a second time.',
                   'this licence will be bound to account 8000123 - is that correct? (y/n)',
                   '3 licences are stored on this machine',
                   'the licence could not be refreshed (code 20) - the current lease keeps working.')) {
    $checked++
    if ((Find-FaText $t) -notmatch $faProbe) { $missing += "rule : $t" }
  }
  $script:MapsimLang = 'en'
  Assert ($checked -ge 20) "the gate sentences were actually examined ($checked of them)"
  Assert ($missing.Count -eq 0) "every account-gate sentence answers in Persian ($($missing.Count) uncovered: $($missing -join ' | '))"

  # ---------------------------------------------------------------- the two menus tell one story
  if ([System.IO.File]::Exists($Sh)) {
    $raw = Get-Content -LiteralPath $Sh -Raw
    $body = [regex]::Match($raw, '(?s)account_gate_note\(\)\s*\{.*?\n\}').Value
    Assert ($body.Length -gt 0) 'the shell menu has one account_gate_note to compare against'
    foreach ($code in @(17, 18, 19)) {
      $script:Events = @()
      $script:AgentOutput = ''
      $null = Write-AccountGateNote $code
      $win = @( @(Get-Lines | Where-Object { $_.Trim().Length -gt 0 })[0] -replace '^\s*\[[ A-Z]+\]\s*', '' )
      $posix = [regex]::Match($body, ('(?s)' + $code + '\)[\s\S]*?msg_problem "([^"]+)"')).Groups[1].Value
      Assert ($posix -eq $win) "the shell menu says exactly the same thing for code $code"
    }
    # Code 14 is two stories now, so the comparison runs per branch. Reading only the first
    # sentence of the block is exactly how B-130 hid here: both menus agreed about the wrong
    # half and disagreed about the right one.
    $fourteen = [regex]::Match($body, '(?s)14\)([\s\S]*?)return 0 ;;').Groups[1].Value
    $posix14 = @([regex]::Matches($fourteen, 'msg_problem "([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    Assert ($posix14.Count -eq 2) "the shell menu answers code 14 twice, locally and from the server ($($posix14.Count))"
    $win14 = @()
    foreach ($token in @('ACCOUNT_DECLINED', 'HTTP_422')) {
      $script:Events = @()
      $script:AgentOutput = Agent-Stream $token
      $null = Write-AccountGateNote 14
      $win14 += @( @(Get-Lines | Where-Object { $_.Trim().Length -gt 0 })[0] -replace '^\s*\[[ A-Z]+\]\s*', '' )
    }
    if ($posix14.Count -eq 2) {
      Assert ($posix14[0] -eq $win14[0]) 'the shell local-stop branch of code 14 says what the Windows one says'
      Assert ($posix14[1] -eq $win14[1]) 'the shell server-refusal branch of code 14 says what the Windows one says'
    }
    Assert ($raw -match 'AGENT_LAST_OUT=\$\(printf') 'the shell menu keeps the activation answer so it can tell the two apart'
    Assert ($raw -match 'AGENT_LAST_OUT=\$\(agent_invoke refresh') 'the shell menu keeps the refresh answer for the same reason'
    Assert ($raw -match 'agent_error_code\(\)') 'the shell menu reads the same token the Windows menu reads'
  }
  else {
    Say "skip: the shell menu was not found at $Sh"
  }
}
finally { Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue }
if ($fails) { throw "$fails account-gate menu test(s) failed." }
Say 'account gate harness ok: the account is agreed before the serial, the refusals stay separate, and code 14 says which half of it happened.'
