# Amelia Job Search: installer, updater and launcher in one file (built into Amelia Job Search.exe by build-exe.ps1).
# Every run: loading screen -> install if missing -> check GitHub for a newer widget -> open the widget window.
# Touches only %LOCALAPPDATA%\AmeliaJobStation and one Desktop shortcut. No admin, no services, no hidden tasks.
param([switch]$NoWindow, [switch]$Handoff)
$LauncherVersion = "1.2.6"
$ErrorActionPreference = "Stop"
$Repo = "https://raw.githubusercontent.com/cdowns78999/amelia-job-station/main"
$Home2 = Join-Path $env:LOCALAPPDATA "AmeliaJobSearch"
$Widget = Join-Path $Home2 "widget.html"
$VerFile = Join-Path $Home2 "version.json"
$Profile2 = Join-Path $Home2 "chrome-profile"
$Log = Join-Path $Home2 "launcher.log"

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
# ---------- install screen (first install only) and welcome screen (every later start), widget colours ----------
# First install: about 10 seconds, six notes gliding past (current one lit, one faded above and below) and a segmented bar to 100%.
# Every later start: a short welcome, then straight to the widget.
$IsFirst = -not (Test-Path $Widget)
$ResumePath = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "Resume"
$Notes = @(
  "Installing the app to $Home2",
  "Checking for the newest version. Updates arrive on their own.",
  "Loading the widget and the US city list. Soon you will pick where to work.",
  "Adding your J icon and desktop shortcut. Next time, one click opens everything.",
  "Creating your Resume folder at $ResumePath. Your resume PDF will live here.",
  "Opening your widget. Step 1 is your resume, and it takes about 2 clicks."
)
# ---- install screen drawing (start) ----
function Get-RoundPath([double]$x, [double]$y, [double]$w, [double]$h, [double]$r) {
  $p = New-Object Drawing.Drawing2D.GraphicsPath
  $d = $r * 2
  $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
  $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
  $p.CloseFigure(); return $p
}
function Draw-Screen($g, [double]$pct, [double]$pos, [bool]$first, $notes) {
  $g.SmoothingMode = "AntiAlias"; $g.TextRenderingHint = "ClearTypeGridFit"
  $g.Clear([Drawing.Color]::FromArgb(5, 9, 14))
  $cy = [Drawing.Color]::FromArgb(56, 232, 255)
  $g.DrawRectangle((New-Object Drawing.Pen($cy, 1)), 0, 0, 599, 319)
  $fT = New-Object Drawing.Font("Impact", 20); $fP = New-Object Drawing.Font("Segoe UI Semibold", 11)
  $fN = New-Object Drawing.Font("Consolas", 22, [Drawing.FontStyle]::Bold); $fS = New-Object Drawing.Font("Segoe UI", 10)
  $sf = New-Object Drawing.StringFormat; $sf.Trimming = "EllipsisCharacter"; $sf.FormatFlags = "NoWrap"; $sf.LineAlignment = "Center"
  if ($first) {
    $g.DrawString("INSTALLING AMELIA JOB SEARCH", $fT, [Drawing.Brushes]::White, 28, 18)
    for ($i = 0; $i -lt $notes.Count; $i++) {
      $d = $i - $pos; $ad = [math]::Abs($d)
      if ($ad -gt 1.45) { continue }
      $a = [math]::Max(0.0, [math]::Min(1.0, 1.0 - 0.72 * $ad))
      $x = 28; $w = 544; $h = 44; $y = 148 + $d * 58 - $h / 2
      $path = Get-RoundPath $x $y $w $h 22
      $g.FillPath((New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb([int](32 * $a), 255, 255, 255))), $path)
      $g.DrawPath((New-Object Drawing.Pen([Drawing.Color]::FromArgb([int](200 * $a), 255, 255, 255), 1)), $path)
      $tb = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb([int](255 * $a), 255, 255, 255))
      $rc = New-Object Drawing.RectangleF(($x + 20), $y, ($w - 36), $h)
      $g.DrawString($notes[$i], $fP, $tb, $rc, $sf)
    }
    # segmented bar and percent
    $segs = 40; $on = [int][math]::Floor($pct / 100 * $segs)
    for ($s = 0; $s -lt $segs; $s++) {
      $col = if ($s -lt $on) { $cy } else { [Drawing.Color]::FromArgb(40, 255, 255, 255) }
      $g.FillRectangle((New-Object Drawing.SolidBrush($col)), (30 + $s * 12), 262, 9, 22)
    }
    $g.DrawString(("{0}%" -f [int][math]::Round($pct)), $fN, [Drawing.Brushes]::White, 512, 256)
  } else {
    $g.DrawString("AMELIA JOB SEARCH", $fT, [Drawing.Brushes]::White, 28, 18)
    $g.DrawString("WELCOME BACK", $fS, (New-Object Drawing.SolidBrush($cy)), 30, 62)
    $path = Get-RoundPath 28 128 544 44 22
    $g.FillPath((New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(32, 255, 255, 255))), $path)
    $g.DrawPath((New-Object Drawing.Pen([Drawing.Color]::FromArgb(200, 255, 255, 255), 1)), $path)
    $g.DrawString("Opening your widget.", $fP, [Drawing.Brushes]::White, (New-Object Drawing.RectangleF(48, 128, 508, 44)), $sf)
  }
}
# ---- install screen drawing (end) ----
$f = New-Object Windows.Forms.Form
$f.FormBorderStyle = "None"; $f.StartPosition = "CenterScreen"; $f.Size = New-Object Drawing.Size(600, 320)
$f.BackColor = [Drawing.Color]::FromArgb(5, 9, 14); $f.TopMost = $true; $f.Opacity = 0
$pb = New-Object Windows.Forms.PictureBox; $pb.Dock = "Fill"; $f.Controls.Add($pb)
$script:bmp = New-Object Drawing.Bitmap(600, 320)
$script:cur = 0.0; $script:pos = 0.0; $script:t0 = Get-Date
function Paint-Screen { $g = [Drawing.Graphics]::FromImage($script:bmp); Draw-Screen $g $script:cur $script:pos $IsFirst $Notes; $g.Dispose(); $pb.Image = $script:bmp; $pb.Refresh(); [Windows.Forms.Application]::DoEvents() }
function Step($text, $pct) {
  Add-Content -Path $Log -Value "$(Get-Date -Format s) $text" -ErrorAction SilentlyContinue
  if ($NoWindow) { return }
  if (-not $IsFirst) { [Windows.Forms.Application]::DoEvents(); return }
  # which of the six notes belongs to this moment of the real install
  $idx = if ($pct -le 15) { 0 } elseif ($pct -le 50) { 1 } elseif ($pct -le 65) { 2 } elseif ($pct -le 85) { 3 } elseif ($pct -le 92) { 4 } else { 5 }
  $target = [double]$pct; $endPos = [double]$idx
  # a first install takes at least about 10 seconds: each moment is not shown before its share of the ten seconds
  $due = $script:t0.AddMilliseconds($target * 100)
  $ms = [math]::Max(0.0, ($due - (Get-Date)).TotalMilliseconds)
  $frames = [math]::Max(1, [int]($ms / 40))
  $c0 = $script:cur; $p0 = $script:pos
  for ($k = 1; $k -le $frames; $k++) { $script:cur = $c0 + ($target - $c0) * $k / $frames; $script:pos = $p0 + ($endPos - $p0) * $k / $frames; Paint-Screen; if ($ms -gt 0) { Start-Sleep -Milliseconds 40 } }
}
if (-not $NoWindow) { Paint-Screen; $f.Show(); for ($i = 0; $i -le 20; $i++) { $f.Opacity = $i / 20; [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 30 } }

try {
  New-Item -ItemType Directory -Force -Path $Home2 | Out-Null
  Step "CHECKING THE INSTALL" 15
  $local = if (Test-Path $VerFile) { (Get-Content $VerFile -Raw | ConvertFrom-Json).widget } else { "0.0.0" }

  Step "CHECKING FOR AN UPDATE" 40
  $remote = $null; $vj = $null
  try { $vj = Invoke-RestMethod -Uri "$Repo/version.json" -TimeoutSec 5; $remote = $vj.widget } catch { Step "OFFLINE, USING THE INSTALLED VERSION" 45 }

  # Launcher self-update (2026-11-12): when GitHub lists a newer launcher, fetch the newest launcher script,
  # check it, and hand over to it. It runs this same flow, so the widget update still happens before opening.
  if (-not $Handoff -and $vj -and $vj.launcher -and ([version]$vj.launcher -gt [version]$LauncherVersion)) {
    try {
      Step "UPDATING THE LAUNCHER TO $($vj.launcher)" 50
      $next = Join-Path $Home2 "launcher-core.ps1"
      Invoke-WebRequest -Uri "$Repo/installer/Amelia%20Job%20Search.ps1" -OutFile "$next.download" -TimeoutSec 20 -UseBasicParsing
      $code = Get-Content "$next.download" -Raw; $perr = $null
      [void][System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$perr)
      if ($perr.Count -or $code -notmatch '\$LauncherVersion = "' -or $code.Length -lt 3000) { throw "the new launcher did not look right" }
      Move-Item "$next.download" $next -Force
      $f.Close()
      Start-Process -FilePath "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$next`"", "-Handoff")
      exit
    } catch { Add-Content -Path $Log -Value "$(Get-Date -Format s) launcher update skipped: $($_.Exception.Message)" -ErrorAction SilentlyContinue; Remove-Item "$Home2\launcher-core.ps1.download" -ErrorAction SilentlyContinue }
  }

  if ($remote -and ([version]$remote -gt [version]$local -or -not (Test-Path $Widget))) {
    Step "INSTALLING VERSION $remote" 65
    $tmp = "$Widget.download"
    Invoke-WebRequest -Uri "$Repo/widget/widget.html" -OutFile $tmp -TimeoutSec 20 -UseBasicParsing
    $body = Get-Content $tmp -Raw
    # sanity check before swapping: right file, sane size
    if ($body -notmatch "AMELIA" -or $body.Length -lt 5000 -or $body.Length -gt 2000000) { Remove-Item $tmp; throw "the downloaded widget did not look right, kept the old one" }
    if (Test-Path $Widget) { Copy-Item $Widget "$Widget.previous" -Force }
    Move-Item $tmp $Widget -Force
    @{ widget = $remote } | ConvertTo-Json | Set-Content $VerFile
    # the city and zip list the Job search intake uses (best effort; the widget also has an online fallback)
    try { Invoke-WebRequest -Uri "$Repo/widget/us-places.js" -OutFile (Join-Path $Home2 "us-places.js") -TimeoutSec 30 -UseBasicParsing } catch {}
  } elseif (-not (Test-Path $Widget)) {
    # GitHub not reachable (offline, or repo not public yet): install the copy bundled in the zip.
    $here = Split-Path ([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) -Parent
    if ($PSScriptRoot) { $here = $PSScriptRoot }
    $bund = Join-Path $here "widget.html"
    if (-not (Test-Path $bund)) { throw "no internet and no bundled widget.html next to the installer" }
    Step "INSTALLING THE BUNDLED VERSION" 65
    Copy-Item $bund $Widget -Force
    $bp = Join-Path $here "us-places.js"; if (Test-Path $bp) { Copy-Item $bp (Join-Path $Home2 "us-places.js") -Force }
    $bv = Join-Path $here "version.json"
    if (Test-Path $bv) { Copy-Item $bv $VerFile -Force } else { @{ widget = "0.0.0" } | ConvertTo-Json | Set-Content $VerFile }
  }

  Step "MAKING THE SHORTCUT" 85
  # J icon for the shortcut (the EXE carries it too); fetched once, then reused
  $ico = Join-Path $Home2 "amelia.ico"
  # Icon refresh (1.2.1): when version.json lists a newer "icon" than the one on disk, fetch it again and re-point
  # the existing shortcut, so icon changes reach people who installed before.
  $icoVerFile = "$ico.ver"; $icoLocal = if (Test-Path $icoVerFile) { (Get-Content $icoVerFile -Raw).Trim() } else { "1" }
  $icoNew = ($vj -and $vj.icon -and [string]$vj.icon -ne $icoLocal)
  if ((-not (Test-Path $ico)) -or $icoNew) {
    try {
      Invoke-WebRequest -Uri "$Repo/installer/art/amelia.ico" -OutFile "$ico.download" -TimeoutSec 15 -UseBasicParsing
      if ((Get-Item "$ico.download").Length -gt 1000) { Move-Item "$ico.download" $ico -Force; if ($vj -and $vj.icon) { Set-Content $icoVerFile ([string]$vj.icon) } } else { Remove-Item "$ico.download" -ErrorAction SilentlyContinue }
    } catch { Remove-Item "$ico.download" -ErrorAction SilentlyContinue }
  }
  $lnk = Join-Path ([Environment]::GetFolderPath("Desktop")) "Amelia Job Search.lnk"
  if ($icoNew -and (Test-Path $lnk) -and (Test-Path $ico)) {
    try { $w0 = New-Object -ComObject WScript.Shell; $s0 = $w0.CreateShortcut($lnk); $s0.IconLocation = "$ico,0"; $s0.Save(); Start-Process "ie4uinit.exe" -ArgumentList "-show" -WindowStyle Hidden } catch {}
  }
  $self = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
  if ($self -match "\\Amelia Job Search\.exe$") {
    $exeHome = Join-Path $Home2 "Amelia Job Search.exe"
    if ($self -ne $exeHome) { Copy-Item $self $exeHome -Force }
    if (-not (Test-Path $lnk)) { $w = New-Object -ComObject WScript.Shell; $sc = $w.CreateShortcut($lnk); $sc.TargetPath = $exeHome; $sc.WorkingDirectory = $Home2; if (Test-Path $ico) { $sc.IconLocation = "$ico,0" }; $sc.Save() }
  } elseif (-not (Test-Path $lnk)) {
    # Started from the .ps1 or the backup .bat: keep a copy of this script in the install folder and point the
    # Desktop shortcut at it (or at the installed exe, if an earlier exe run left one), so there is always one shortcut.
    $exeHome = Join-Path $Home2 "Amelia Job Search.exe"
    $w = New-Object -ComObject WScript.Shell; $sc = $w.CreateShortcut($lnk); $sc.WorkingDirectory = $Home2
    if (Test-Path $exeHome) { $sc.TargetPath = $exeHome }
    elseif ($PSCommandPath) {
      $psHome2 = Join-Path $Home2 "Amelia Job Search.ps1"
      if ($PSCommandPath -ne $psHome2) { Copy-Item $PSCommandPath $psHome2 -Force }
      $sc.TargetPath = "powershell.exe"
      $sc.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$psHome2`""
    }
    if ($sc.TargetPath) { if (Test-Path $ico) { $sc.IconLocation = "$ico,0" }; $sc.Save() }
  }

  $chromePath = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
  Step "RUNNING THE CONNECTION CHECKS" 92
  # Real checks, no API keys. Results go to checks.js beside the widget so the first-open screen can show them.
  function Chk($name, $ok, $note) { [pscustomobject]@{ name = $name; ok = [bool]$ok; note = $note } }
  $checks = @()
  $checks += Chk "Widget installed" (Test-Path $Widget) $Widget
  $gh = $null; try { $gh = Invoke-RestMethod -Uri "$Repo/version.json" -TimeoutSec 5 } catch {}
  $checks += Chk "GitHub update channel" ($null -ne $gh) $(if ($gh) { "latest widget $($gh.widget)" } else { "could not reach the repo" })
  # AJS_HOST: LIVE = Netlify. AT CUTOVER set to https://amelia-job-hunt-vercel.vercel.app (relay-base.txt next to the key overrides it).
  $AjsHost = "https://amelia-job-hunt.netlify.app"
  try { $rb = (Get-Content (Join-Path $env:LOCALAPPDATA "AmeliaRelay\relay-base.txt") -Raw -ErrorAction Stop).Trim().TrimEnd('/'); if ($rb -match '^https://[a-z0-9.-]+$') { $AjsHost = $rb } } catch {}
  $app = $false; try { $r = Invoke-WebRequest -Uri "$AjsHost/api/relay" -Method Options -TimeoutSec 8 -UseBasicParsing; $app = ($r.StatusCode -eq 204) } catch {}
  $checks += Chk "Amelia Job Search app ($($AjsHost -replace '^https://',''))" $app $(if ($app) { "relay answering" } else { "relay not answering yet" })
  $gsi = $false; try { $g = Invoke-WebRequest -Uri "https://accounts.google.com/gsi/client" -TimeoutSec 8 -UseBasicParsing; $gsi = ($g.StatusCode -eq 200) } catch {}
  $checks += Chk "Google sign-in reachable" $gsi "used to pair on the app"
  $checks += Chk "Chrome installed" ([bool]$chromePath) $(if ($chromePath) { $chromePath } else { "install Google Chrome" })
  $docs = [Environment]::GetFolderPath("MyDocuments")
  $resume = Join-Path $docs "Resume"
  # Save them a step: make Documents\Resume if it is missing. Never touches files already inside it.
  if (-not (Test-Path $resume)) { try { New-Item -ItemType Directory -Path $resume -Force | Out-Null } catch {} }
  $checks += Chk "Resume folder" (Test-Path $resume) $resume
  # One-click links for the widget (2026-11-12), current user only, no admin:
  #   ameliajobs://resume  opens Documents\Resume in File Explorer
  #   ameliajobs://copy    copies the newest resume PDF from Downloads (last 20 minutes) into Documents\Resume
  # The helper only knows these two fixed jobs. Anything else in the link just opens the folder.
  try {
    $helper = Join-Path $Home2 "resume-helper.ps1"
    Set-Content -Path $helper -Encoding UTF8 -Value @'
param([string]$Link = "")
$resume = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "Resume"
if (-not (Test-Path $resume)) { New-Item -ItemType Directory -Path $resume -Force | Out-Null }
Add-Type -AssemblyName System.Windows.Forms
function Note($m) { [System.Windows.Forms.MessageBox]::Show($m, "Amelia Job Search") | Out-Null }
# 1.2.4: snap a window to the left or right half of its monitor (fixed job, current user only)
Add-Type -Namespace AJS -Name Win -MemberDefinition @"
[DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hgt, bool r);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
"@
function Win-Title([IntPtr]$h) { $sb = New-Object System.Text.StringBuilder 512; [void][AJS.Win]::GetWindowText($h, $sb, 512); $sb.ToString() }
function Wait-BrowserFront([string]$pname, [IntPtr]$before, [int]$secs = 10) {
  # the browser window that just opened comes to the front; take it once its process is the browser
  $end = (Get-Date).AddSeconds($secs)
  while ((Get-Date) -lt $end) {
    $h = [AJS.Win]::GetForegroundWindow(); $id = [uint32]0; [void][AJS.Win]::GetWindowThreadProcessId($h, [ref]$id)
    $pr = Get-Process -Id $id -ErrorAction SilentlyContinue
    if ($pr -and $pr.ProcessName -eq $pname -and $h -ne $before -and (Win-Title $h)) { return $h }
    Start-Sleep -Milliseconds 300
  }
  return [IntPtr]::Zero
}
function Snap-Handle([IntPtr]$h, [string]$side) {
  if ($h -eq [IntPtr]::Zero) { return $false }
  $wa = [System.Windows.Forms.Screen]::FromHandle($h).WorkingArea; $half = [int]($wa.Width / 2)
  [void][AJS.Win]::ShowWindow($h, 9); $x = if ($side -eq "left") { $wa.Left } else { $wa.Left + $half }
  [void][AJS.Win]::MoveWindow($h, $x, $wa.Top, $half, $wa.Height, $true); [void][AJS.Win]::SetForegroundWindow($h); return $true
}
if ($Link -match '^ameliajobs://open/?\?u=([^&]+)(.*)$') {
  # 1.2.2: open an https page in the person's DEFAULT browser (the widget lives in a private Chrome profile)
  # 1.2.4: &snap=right puts that browser window on the right half; &paste=1 (gemini.google.com only) pastes the copied prompt once, never presses Enter
  $u = [uri]::UnescapeDataString($Matches[1]); $extra = $Matches[2]
  if (-not ($u -match '^https://[^\s"''<>]+$' -and $u.Length -lt 2000)) { exit }
  $snap = if ($extra -match '(^|&)snap=(left|right)') { $Matches[2] } else { "" }
  $paste = ($extra -match '(^|&)paste=1') -and ($u -match '^https://gemini\.google\.com/')
  if (-not $snap) { Start-Process $u; exit }
  $prog = ""; try { $prog = (Get-ItemProperty "HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice" -ErrorAction Stop).ProgId } catch {}
  $map = @{ "ChromeHTML" = @("chrome", "$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe");
            "MSEdgeHTM" = @("msedge", "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe");
            "BraveHTML" = @("brave", "$env:ProgramFiles\BraveSoftware\Brave-Browser\Application\brave.exe", "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\Application\brave.exe") }
  $key = $map.Keys | Where-Object { $prog -like "$_*" } | Select-Object -First 1
  $t0 = Get-Date; $before = [AJS.Win]::GetForegroundWindow()
  if ($key) {
    $exe = $map[$key][1..3] | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if ($exe) { Start-Process $exe -ArgumentList @("--new-window", $u) } else { Start-Process $u }
    $pname = $map[$key][0]
  } elseif ($prog -like "Firefox*") { Start-Process $u; $pname = "firefox" } else { Start-Process $u; exit }
  $h = Wait-BrowserFront $pname $before
  [void](Snap-Handle $h $snap)
  if ($paste -and $h -ne [IntPtr]::Zero) {
    $end = (Get-Date).AddSeconds(12); while ((Get-Date) -lt $end -and (Win-Title $h) -notmatch 'Gemini') { Start-Sleep -Milliseconds 500 }
    Start-Sleep -Milliseconds 1800
    [void][AJS.Win]::SetForegroundWindow($h); Start-Sleep -Milliseconds 250
    if ([AJS.Win]::GetForegroundWindow() -eq $h -and (Win-Title $h) -match 'Gemini') { [System.Windows.Forms.SendKeys]::SendWait("^v") }
  }
  exit
}
if ($Link -match '^ameliajobs://resume/?\?snap=(left|right)$') {
  # 1.2.4: open the Resume folder and snap that Explorer window
  $side = $Matches[1]; $sh = New-Object -ComObject Shell.Application
  Start-Process explorer.exe -ArgumentList "`"$resume`""
  $end = (Get-Date).AddSeconds(8); $hw = [IntPtr]::Zero
  while ((Get-Date) -lt $end -and $hw -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 400
    foreach ($w in @($sh.Windows())) { try { if ($w.Document.Folder.Self.Path -eq $resume) { $hw = [IntPtr]$w.HWND } } catch {} }
  }
  [void](Snap-Handle $hw $side)
  exit
}
if ($Link -match '^ameliajobs://copy/?$') {
  $dl = Join-Path $env:USERPROFILE "Downloads"
  try { $x = (Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders" -ErrorAction Stop)."{374DE290-123F-4565-9164-39C4925E467B}"; if ($x -and (Test-Path $x)) { $dl = $x } } catch {}
  # 1.2.3: one-click step 3. The result goes to copy-status.js, which the widget reads (no pop-up).
  $status = Join-Path $env:LOCALAPPDATA "AmeliaJobSearch\copy-status.js"
  function Say($ok, $msg, $file) { $o = @{ at = (Get-Date -Format s); ok = $ok; msg = $msg; file = $file } | ConvertTo-Json -Compress; Set-Content -Path $status -Value "window.AJS_COPY = $o;" -Encoding UTF8 }
  $since = (Get-Date).AddMinutes(-60)
  # a real PDF only: right size, starts with %PDF, from the last hour
  $pdfs = @(Get-ChildItem -LiteralPath $dl -Filter *.pdf -File -ErrorAction SilentlyContinue | Where-Object {
    $_.LastWriteTime -ge $since -and $_.Length -gt 1000 -and $_.Length -lt 50MB -and $(try { $fs = [IO.File]::OpenRead($_.FullName); $b = New-Object byte[] 4; [void]$fs.Read($b, 0, 4); $fs.Close(); ($b -join ",") -eq "37,80,68,70" } catch { $false }) })
  if (-not $pdfs.Count) { Say $false "No resume PDF in Downloads from the last hour. Download it from Gemini, then press the button again." ""; exit }
  # resume in the name wins, then the newest one
  $pick = $pdfs | Sort-Object @{ Expression = { $_.Name -match 'resume|cv' }; Descending = $true }, @{ Expression = { $_.LastWriteTime }; Descending = $true } | Select-Object -First 1
  $hash = (Get-FileHash -LiteralPath $pick.FullName).Hash
  $same = Get-ChildItem -LiteralPath $resume -Filter *.pdf -File -ErrorAction SilentlyContinue | Where-Object { (Get-FileHash -LiteralPath $_.FullName).Hash -eq $hash } | Select-Object -First 1
  if ($same) { Say $true "Already in your Resume folder." $same.Name; exit }
  $base = "Resume " + (Get-Date -Format "yyyy-MM-dd"); $dest = Join-Path $resume "$base.pdf"; $n = 2
  while (Test-Path $dest) { $dest = Join-Path $resume "$base ($n).pdf"; $n++ }
  Copy-Item -LiteralPath $pick.FullName -Destination $dest
  if ((Get-FileHash -LiteralPath $dest).Hash -ne $hash) { Remove-Item $dest -ErrorAction SilentlyContinue; Say $false "The copy did not match. Press the button again." ""; exit }
  Say $true "Copied to your Resume folder." (Split-Path $dest -Leaf)
  exit
}
Start-Process explorer.exe -ArgumentList "`"$resume`""
'@
    $cls = "HKCU:\Software\Classes\ameliajobs"
    New-Item -Path "$cls\shell\open\command" -Force | Out-Null
    Set-ItemProperty -Path $cls -Name "(default)" -Value "URL:Amelia Job Search"
    Set-ItemProperty -Path $cls -Name "URL Protocol" -Value ""
    Set-ItemProperty -Path "$cls\shell\open\command" -Name "(default)" -Value ("`"$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe`" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$helper`" `"%1`"")
  } catch {}
  # Search computer (Chad's PC only, 2026-12-01): when this PC holds the relay key, make sure the Amelia Listener task is running.
  # Other people's PCs have no key file, so this does nothing there. ASCII only (PowerShell 5.1).
  $relayKey = Join-Path (Join-Path $env:LOCALAPPDATA "AmeliaRelay") "relay-key.txt"
  if (Test-Path $relayKey) {
    $lt = Get-ScheduledTask -TaskName "Amelia Listener" -ErrorAction SilentlyContinue
    if ($lt -and $lt.State -ne "Running") { try { Start-ScheduledTask -TaskName "Amelia Listener" -ErrorAction Stop } catch {} ; Start-Sleep -Milliseconds 800; $lt = Get-ScheduledTask -TaskName "Amelia Listener" -ErrorAction SilentlyContinue }
    $checks += Chk "Search computer listener" ([bool]($lt -and $lt.State -eq "Running")) $(if ($lt -and $lt.State -eq "Running") { "on, picks up approved searches" } elseif ($lt) { "could not start the Amelia Listener task" } else { "Amelia Listener task not set up" })
  }
  $checks += Chk "Open Resume folder link" (Test-Path "HKCU:\Software\Classes\ameliajobs\shell\open\command") "the widget's Open my Resume folder link"
  $json = @{ at = (Get-Date -Format s); version = $(if (Test-Path $VerFile) { (Get-Content $VerFile -Raw | ConvertFrom-Json).widget } else { "0.0.0" }); checks = $checks } | ConvertTo-Json -Depth 4 -Compress
  Set-Content -Path (Join-Path $Home2 "checks.js") -Value "window.AJS_CHECKS = $json;" -Encoding UTF8

  Step "OPENING THE STATION" 100
  $chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
  $ver = if (Test-Path $VerFile) { (Get-Content $VerFile -Raw | ConvertFrom-Json).widget } else { "0.0.0" }
  $url = "file:///" + ($Widget -replace "\\", "/") + "?v=" + $ver + "&l=" + $LauncherVersion + $(if ($resume) { "&r=" + [uri]::EscapeDataString($resume) } else { "" })
  if ($chrome) { Start-Process $chrome -ArgumentList @("--app=$url", "--user-data-dir=$Profile2", "--window-size=820,900", "--allow-file-access-from-files") }
  else { Start-Process $url }
  Start-Sleep -Milliseconds 600
} catch {
  Step "PROBLEM: $($_.Exception.Message)" 100
  [Windows.Forms.MessageBox]::Show("Amelia Job Search could not finish: $($_.Exception.Message)`nThe log is at $Log", "Amelia Job Search") | Out-Null
} finally { if (-not $NoWindow) { $f.Close() } }
