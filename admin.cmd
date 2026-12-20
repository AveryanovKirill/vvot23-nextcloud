@echo off
powershell.exe -NoProfile -Command "$s=Import-Clixml ($env:LOCALAPPDATA+'\vvot23-cw2\NC_ADMIN_PASSWORD.xml'); if($s){Set-Clipboard -Value ([Net.NetworkCredential]::new('', $s).Password); Write-Host 'Admin password copied to clipboard.'}"
