#!/bin/sh
# Цикл скрапера в контейнере: проход p.py --once раз в INTERVAL секунд.
# p.py на каждый проход пишет ~2 МБ в debug/ и logs/ — старше 3 ч удаляем, monitor.log ротируем.
INTERVAL="${INTERVAL:-300}"
mkdir -p /app/logs /app/debug
while true; do
  python -u p.py --once || echo "[run.sh] $(date '+%F %T') проход неудачный"
  find /app/debug /app/logs -type f -mmin +180 ! -name 'monitor.log*' -delete 2>/dev/null
  if [ -f /app/logs/monitor.log ] && [ "$(wc -c < /app/logs/monitor.log)" -gt 20000000 ]; then
    mv /app/logs/monitor.log /app/logs/monitor.log.1
  fi
  sleep "$INTERVAL"
done
