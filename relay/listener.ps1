# Amelia relay listener. Runs on Chad's PC only. Polls the relay every 60 seconds, runs one search at a time
# through Claude Code under the dedicated account, and sends the txt back.
# Setup: put the relay key (same value as Netlify env RELAY_KEY) in %LOCALAPPDATA%\AmeliaRelay\relay-key.txt.
# Optional: %LOCALAPPDATA%\AmeliaRelay\claude-config-dir.txt holds the CLAUDE_CONFIG_DIR of the dedicated account.
param([switch]$Once, [switch]$Hold, [switch]$Headless, [switch]$TestsOnly, [string]$Base = "https://amelia-job-hunt.netlify.app")

$ErrorActionPreference = "Stop"
$Version = "0.1.0"
$Home2 = Join-Path $env:LOCALAPPDATA "AmeliaRelay"
$Runs = Join-Path $Home2 "runs"
New-Item -ItemType Directory -Force -Path $Runs | Out-Null
$KeyFile = Join-Path $Home2 "relay-key.txt"
# Relay host switch (2026-12-10): relay-base.txt holds the host (for example the Vercel address); else -Base.
# LIVE default = Netlify (param above). AT CUTOVER: write https://amelia-job-hunt-vercel.vercel.app into relay-base.txt (no code edit), or change the -Base default.
$BaseFile = Join-Path $Home2 "relay-base.txt"
if (-not $PSBoundParameters.ContainsKey('Base') -and (Test-Path $BaseFile)) { $b = (Get-Content $BaseFile -Raw).Trim().TrimEnd('/'); if ($b -match '^https://[a-z0-9.-]+$') { $Base = $b } }
if (-not (Test-Path $KeyFile)) { Write-Host "No relay key at $KeyFile. Stopping."; exit 1 }
$Key = (Get-Content $KeyFile -Raw).Trim()
$CfgFile = Join-Path $Home2 "claude-config-dir.txt"
$Template = Get-Content (Join-Path $PSScriptRoot "prompt-template.txt") -Raw

function Relay($body) {
  $body.version = $Version
  Invoke-RestMethod -Method Post -Uri "$Base/api/relay" -Headers @{ "X-Relay-Key" = $Key } `
    -ContentType "application/json" -Body ($body | ConvertTo-Json -Depth 6 -Compress) -TimeoutSec 30
}
function Say($id, $line) { Write-Host $line; try { Relay @{ op = "progress"; id = $id; lines = @($line) } | Out-Null } catch {} }

$Boards = @("weworkremotely", "remoteco", "remoteok", "flexjobs", "workingnomads", "himalayas", "wellfound")

# One request can hold several parts (2026-11-12): on site runs once per station (indeed, linkedin),
# remote runs once over the picked boards. Each part writes its own txt; the clusters are joined into one file.
function Run-Part($id, $dir, $lane, $r, $total, $deadline) {
  $out = Join-Path $dir "part-$lane.txt"
  $cities = $(if ($lane -eq "remote") { "remote" } elseif ($r.cities) { $r.cities -join "; " } else { "remote" })
  $prompt = $Template.Replace("{LANE}", $lane).Replace("{KINDS}", ($r.kinds -join ", ")).Replace("{CITIES}", $cities).Replace("{ZIP}", "$($r.zip)").Replace("{MILES}", "$($r.miles)").Replace("{MODE}", $r.mode).Replace("{BOARDS}", ((@($r.boards) | Where-Object { $_ }) -join ", ")).Replace("{TOTAL}", "$total").Replace("{OUT}", $out)
  $pf = Join-Path $dir "prompt-$lane.txt"
  Set-Content -Path $pf -Value $prompt -Encoding UTF8
  Say $id "Starting the $lane part."
  if (Test-Path $CfgFile) { $env:CLAUDE_CONFIG_DIR = (Get-Content $CfgFile -Raw).Trim() }
  if (-not $Headless) {
    # 2026-11-30 (Chad): the natural way. Open a normal Claude Code window with the search prompt already typed in.
    # Chad answers the trust / permission questions with "yes" and Claude connects to Chrome like any session.
    # This listener waits for the results file, then carries on as before.
    Say $id "Opening Claude for the $lane part. Answer its questions with yes."
    $go = Join-Path $dir "go-$lane.ps1"
    Set-Content -Path $go -Encoding UTF8 -Value ("Set-Location '" + $dir + "'`r`n`$host.UI.RawUI.WindowTitle = 'Miles search - $lane'`r`nclaude --chrome --model sonnet (Get-Content '" + $pf + "' -Raw)`r`n")
    if (Test-Path $out) { Remove-Item $out -Force }
    $win = Start-Process powershell -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-NoExit", "-File", "`"$go`"") -PassThru
    # done = the results file exists and has not changed for 20 seconds
    $last = -1; $same = 0
    while ($true) {
      Start-Sleep -Seconds 10
      if (Test-Path $out) { $len = (Get-Item $out).Length; if ($len -eq $last -and $len -gt 0) { $same++ } else { $same = 0; $last = $len }; if ($same -ge 2) { break } }
      if ($win.HasExited -and -not (Test-Path $out)) { throw "the Claude window was closed before it wrote results" }
      if ((Get-Date) -gt $deadline) { throw "the search ran past 40 minutes" }
    }
    Say $id "The $lane part wrote its results. You can close that Claude window."
    return $out
  }
  $log = Join-Path $dir "claude-$lane.log"
  $p = Start-Process -FilePath "claude" -ArgumentList @("-p", "--chrome", "--model", "sonnet", "--permission-mode", "acceptEdits", "--max-turns", "120", "--allowedTools", ([char]34 + $Allowed + [char]34)) `
    -RedirectStandardInput $pf -RedirectStandardOutput $log -RedirectStandardError (Join-Path $dir "claude-$lane.err") `
    -WorkingDirectory $dir -PassThru -NoNewWindow
  $sent = 0
  while (-not $p.HasExited) {
    Start-Sleep -Seconds 15
    $lines = @(Get-Content $log -ErrorAction SilentlyContinue | Where-Object { $_ -match "^STEP:" })
    if ($lines.Count -gt $sent) { $lines[$sent..($lines.Count - 1)] | ForEach-Object { Write-Host "  CLAUDE  $_" -ForegroundColor Cyan }; try { Relay @{ op = "progress"; id = $id; lines = $lines[$sent..($lines.Count - 1)] } | Out-Null } catch {}; $sent = $lines.Count }
    if ((Get-Date) -gt $deadline) { Stop-Process -Id $p.Id -Force; throw "the search ran past 40 minutes" }
  }
  return $out
}

function Run-Job($job) {
  $id = $job.id; $r = $job.req
  # The server already cleaned every field; check again here so nothing odd reaches the prompt.
  $mode = $(if ($r.mode -in @("onsite", "remote", "both")) { $r.mode } else { "onsite" })
  $lanes = @(@($r.lanes) + @($r.lane) | Where-Object { $_ } | Select-Object -Unique)
  foreach ($l in $lanes) { if ($l -notin @("indeed", "linkedin")) { throw "bad lane" } }
  foreach ($b in @($r.boards | Where-Object { $_ })) { if ($b -notin $Boards) { throw "bad board" } }
  foreach ($v in @($r.kinds + $r.cities)) { if ($v -and $v -notmatch "^[A-Za-z0-9 ,.'\-/]{1,40}$") { throw "bad field" } }
  if ($r.zip -and "$($r.zip)" -notmatch "^\d{5}$") { throw "bad zip" }
  $parts = @()
  if ($mode -ne "remote") { $parts += $(if ($lanes.Count) { $lanes } else { @("indeed") }) }
  if ($mode -ne "onsite") { if (-not @($r.boards | Where-Object { $_ }).Count) { throw "no remote boards picked" }; $parts += "remote" }
  $each = [math]::Max(1, [math]::Ceiling([int]$r.total / $parts.Count))
  $dir = Join-Path $Runs $id; New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $deadline = (Get-Date).AddMinutes(40)
  $clusters = @()
  foreach ($lane in $parts) {
    $f = Run-Part $id $dir $lane $r $each $deadline
    if (Test-Path $f) {
      # keep everything after the title line: the clusters, one blank line apart
      $body = ((Get-Content $f -Raw) -split "\r?\n", 2)
      if ($body.Count -gt 1 -and $body[1].Trim()) { $clusters += $body[1].Trim() }
    } else { Say $id "The $lane part wrote no results file." }
  }
  if (-not $clusters.Count) { throw "the search finished without writing a results file" }
  $out = Join-Path $dir "job-search-relay-$id.txt"
  $count = ([regex]::Matches(($clusters -join "`n"), "(?m)^\s*title:")).Count
  Set-Content -Path $out -Encoding UTF8 -Value ("JOB SEARCH - $(Get-Date -Format yyyy-MM-dd) - $count verified live results`n`n" + ($clusters -join "`n`n") + "`n")
  # -Hold (Miles Desk, 2026-11-30): results wait on the desk; Chad checks them and presses SEND DOWN.
  if ($Hold) { Relay @{ op = "hold"; id = $id } | Out-Null; Write-Host "Results are on the Miles Desk: $out"; return }
  Relay @{ op = "done"; id = $id; txt = (Get-Content $out -Raw) } | Out-Null
  Write-Host "Sent back $out"
}

# Pre-allowed tools so the headless run never stops on a permission prompt: the sweep script, reading skill files,
# writing inside its own run folder, and the Claude in Chrome browser tools. Nothing else.
$Allowed = 'Read,Write,Edit,Glob,Grep,Bash(powershell -File *search-live-urls.ps1*),PowerShell(powershell -File *search-live-urls.ps1*),mcp__claude-in-chrome__*'
# Startup self-check: claude, Chrome, key. The relay sees this PC as awake from the first poll.
try { $cv = (& claude --version) 2>$null; Write-Host "claude $cv" } catch { Write-Host "claude was not found on PATH. Stopping."; exit 1 }
$hasChrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ }
if (-not $hasChrome) { Write-Host "Chrome was not found. LinkedIn and Claude in Chrome searches will fail." }
Write-Host "Amelia relay listener $Version. Watching $Base every 60 seconds. Close this window to stop."
# Busy flag (2026-11-30): the Miles Desk reads this to know a search is running; removed when the listener ends.
# Test email adder (Chad, 2026-12-10): after Chad approves a test email, Claude in Chrome adds it on the
# Google console audience page. The email is checked by a strict pattern and passed as data in a fixed prompt.
function Run-Chrome($template, $email, $tag) {
  $tpl = Get-Content (Join-Path $PSScriptRoot $template) -Raw
  $dir = Join-Path $Home2 "testusers"; New-Item -ItemType Directory -Force $dir | Out-Null
  $pf = Join-Path $dir "$tag-prompt.txt"; Set-Content -Path $pf -Encoding UTF8 -Value ($tpl.Replace("{EMAIL}", $email))
  $log = Join-Path $dir "$tag.log"
  $p = Start-Process -FilePath "claude" -ArgumentList @("-p", "--chrome", "--model", "sonnet", "--max-turns", "40", "--allowedTools", ([char]34 + "mcp__claude-in-chrome__*" + [char]34)) `
    -RedirectStandardInput $pf -RedirectStandardOutput $log -RedirectStandardError (Join-Path $dir "$tag.err") -NoNewWindow -PassThru
  if (-not $p.WaitForExit(15 * 60 * 1000)) { try { $p.Kill() } catch {}; return "FAILED timed out" }
  $hit = Select-String -Path $log -Pattern '^RESULT: ([A-Z_]+.*)$' | Select-Object -Last 1
  if ($hit) { return $hit.Matches[0].Groups[1].Value.Trim() } else { return "FAILED no result line" }
}
# Add, then a separate read-only Claude run checks the list. Not listed = add again. Up to 3 rounds, then fail.
function Add-TestUser($email) {
  if ($email -notmatch '^[a-z0-9._%+-]{1,64}@[a-z0-9.-]{1,180}\.[a-z]{2,24}$') { throw "email failed the pattern check" }
  for ($round = 1; $round -le 3; $round++) {
    $script:TestRounds = $round
    $add = Run-Chrome "testuser-template.txt" $email "add-$round"
    Write-Host "  round $round add: $add"
    if ($add -eq "NEEDS_CHAD") { return "NEEDS_CHAD" }
    $chk = Run-Chrome "testuser-verify.txt" $email "verify-$round"
    Write-Host "  round $round check: $chk"
    if ($chk -eq "NEEDS_CHAD") { return "NEEDS_CHAD" }
    if ($chk -eq "LISTED") { return "ADDED" }
  }
  return "FAILED not listed after 3 rounds"
}
$Busy = Join-Path $Home2 "listener.busy"; Set-Content $Busy $PID
try {
do {
  try {
    $n = if ($TestsOnly) { @{} } else { Relay @{ op = "next" } }
    # -Once from the Miles Desk (2026-11-30): the relay store can lag up to a minute after APPROVE, so keep asking for 3 minutes.
    $tries = 0; while ($Once -and -not $TestsOnly -and -not $n.job -and -not $n.installer -and $tries -lt 12) { Start-Sleep -Seconds 15; $tries++; Write-Host "Waiting for the approved search to reach this PC ($tries)"; $n = Relay @{ op = "next" } }
    if ($n.installer) {
      # Backdoor PUBLISH: run the fixed release script only. The note is a commit message, never a command.
      $say = { param($l) Write-Host $l; try { Relay @{ op = "inst-update"; lines = @($l) } | Out-Null } catch {} }
      try {
        $rel = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "GitHub\amelia-job-station\installer\release.ps1"
        if (-not (Test-Path $rel)) { throw "release.ps1 not found at $rel" }
        $ver = & $rel -Note ([string]$n.installer.note) -Say $say
        Relay @{ op = "inst-update"; status = "done"; version = "$ver"; lines = @("Done: version $ver") } | Out-Null
      } catch { Relay @{ op = "inst-update"; status = "failed"; lines = @("FAILED: $($_.Exception.Message)") } | Out-Null }
    }
    elseif ($n.job) {
      try { Run-Job $n.job } catch { Write-Host "FAILED: $($_.Exception.Message)"; try { Relay @{ op = "fail"; id = $n.job.id; error = $_.Exception.Message } | Out-Null } catch {} }
    }
  } catch { Write-Host "Relay not reachable: $($_.Exception.Message)" }
  try {
    $tn = Relay @{ op = "test-next" }
    if ($tn.email) {
      Write-Host "Adding test user $($tn.email)"
      $r = Add-TestUser ([string]$tn.email)
      Write-Host "Test user result: $r"
      # AFTER checks (2026-12-10): send the verify word and rounds; the relay only accepts "added" with LISTED.
      $verify = if ($r -eq "ADDED") { "LISTED" } else { "" }
      $done = Relay @{ op = "test-done"; email = $tn.email; added = ($r -eq "ADDED"); verify = $verify; rounds = $script:TestRounds; note = ([string]$r).Substring(0, [Math]::Min(100, ([string]$r).Length)) }
      $st = Relay @{ op = "test-status"; email = $tn.email }
      $line = "{0}`t{1}`t{2}`trounds {3}`trelay {4}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $tn.email, $r, $script:TestRounds, $st.state
      Add-Content -Path (Join-Path $Home2 "test-log.txt") -Value $line
      if ($r -eq "ADDED" -and $st.state -eq "added") { Write-Host "PASS relay shows added" -ForegroundColor Green } else { Write-Host "FAIL relay shows $($st.state)" -ForegroundColor Red }
    }
  } catch { Write-Host "Test user step skipped: $($_.Exception.Message)" }
  if (-not $Once) { Start-Sleep -Seconds 60 }
} while (-not $Once)
} finally { Remove-Item $Busy -ErrorAction SilentlyContinue; Write-Host "Listener finished. You can close this window." }
