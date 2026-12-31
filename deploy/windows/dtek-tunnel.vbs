' Скрытый запуск туннеля dtek при входе в Windows (копия лежит в папке Автозагрузки).
Set sh = CreateObject("WScript.Shell")
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""D:\Code___2026\dtek\deploy\windows\dtek-tunnel.ps1""", 0, False
