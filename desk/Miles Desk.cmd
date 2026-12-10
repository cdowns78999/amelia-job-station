@echo off
rem Miles Desk: own port 8231 (8201-8210 are /preview's). Starts the engine if needed, checks it is really the Desk, then opens the window.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "function Is-Desk { try { (Invoke-RestMethod http://127.0.0.1:8231/api/health -TimeoutSec 2).app -eq 'miles-desk' } catch { $false } };" ^
 "if (-not (Is-Desk)) {" ^
 "  $busy = Get-NetTCPConnection -LocalPort 8231 -State Listen -ErrorAction SilentlyContinue;" ^
 "  if ($busy) { $p = Get-Process -Id $busy[0].OwningProcess -ErrorAction SilentlyContinue; Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show('Port 8231 is used by another program (' + $p.ProcessName + ', pid ' + $p.Id + '). Close it, then open Miles Desk again.', 'Miles Desk'); exit 1 }" ^
 "  Start-Process pythonw -ArgumentList 'desk.py' -WorkingDirectory '%~dp0' -WindowStyle Hidden;" ^
 "  for ($i = 0; $i -lt 20 -and -not (Is-Desk); $i++) { Start-Sleep -Milliseconds 250 }" ^
 "};" ^
 "if (Is-Desk) { Start-Process 'C:\Program Files\Google\Chrome\Application\chrome.exe' -ArgumentList '--app=http://127.0.0.1:8231/','--window-size=760,820' } else { Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show('The Miles Desk engine did not start. Check that Python is installed.', 'Miles Desk') }"
