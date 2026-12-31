# Обратный SOCKS-туннель для скрапера dtek на сервере 216.87.53.54.
# Incapsula блокирует IP дата-центров, поэтому Chrome на сервере ходит на dtek-kem.com.ua
# через этот ПК: на сервере открывается 127.0.0.1:1080, трафик выходит с домашнего IP.
# Пользователь dtektun на сервере может только этот проброс (restrict + permitlisten).
# Запускается скрыто при входе в Windows (dtek-tunnel.vbs в папке Автозагрузки).

$mutex = New-Object System.Threading.Mutex($false, 'Local\DtekTunnel')
if (-not $mutex.WaitOne(0)) { exit }   # уже запущен

$key = Join-Path $env:USERPROFILE '.ssh\dtek_tunnel'
$log = Join-Path $env:LOCALAPPDATA 'dtek-tunnel.log'

while ($true) {
    Add-Content -Path $log -Value ("{0} connect" -f (Get-Date -Format s))
    & ssh.exe -N -i $key `
        -o BatchMode=yes -o ExitOnForwardFailure=yes `
        -o ServerAliveInterval=30 -o ServerAliveCountMax=3 `
        -o StrictHostKeyChecking=accept-new `
        -R 127.0.0.1:1080 dtektun@216.87.53.54 2>> $log
    Add-Content -Path $log -Value ("{0} disconnected (exit {1}), retry in 15 s" -f (Get-Date -Format s), $LASTEXITCODE)
    if ((Get-Item $log).Length -gt 1MB) { Remove-Item $log }
    Start-Sleep -Seconds 15
}
