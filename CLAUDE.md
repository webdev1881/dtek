# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Мониторинг графика отключений ДТЭК (Киев, dtek-kem.com.ua): скрапер на Python публикует график в Telegram-бот на Cloudflare Worker и в Firebase для карты `svitlo-map` (отдельный проект). Комментарии и логи — на русском, тексты бота и картинок — на украинском.

## Команды

Тестов в проекте нет (`npm test` в `worker/` — заглушка).

```bash
python -m ruff check .          # линтер; в p.py десятки старых замечаний (в основном W293) — смотреть только на новые
ssh root@216.87.53.54 docker logs --tail 50 dtek   # скрапер на сервере (см. «Где работает скрапер»)

cd worker
npx wrangler deploy --dry-run   # проверить сборку Worker
npx wrangler deploy             # деплой — только вручную, CI Worker не деплоит
npx wrangler tail               # живые логи Worker
```

Проверить отрисовку картинки без скрапинга (нужен локальный `schedule.json` — это сохранённый `DisconSchedule.fact`, в git его нет):

```bash
python -c "import json, schedule_image as s; ts, day = sorted(json.load(open('schedule.json', encoding='utf-8'))['data'].items())[-1]; open('debug/preview.png', 'wb').write(s.render_day('GPV1.1', ts, day['GPV1.1']))"
```

**Локальный запуск `p.py` работает с продом**: он читает `.env`, и если там заданы `WORKER_URL`/`UPLOAD_TOKEN`, успешный проход обновит график в боте и может вызвать рассылку подписчикам. `p.py --once` — один проход (до 3 попыток), без флага — бесконечный цикл.

## Архитектура

```
сервер 216.87.53.54, контейнер dtek: p.py --once (Selenium, Chromium) → publish.py ─┬→ Firebase schedule/ → карта svitlo-map, монитор Zendure
   Chrome → SOCKS 127.0.0.1:1080 → SSH-туннель → домашний ПК → dtek-kem.com.ua      └→ schedule_image.py (PNG) → Worker + KV → Telegram
```

### Где работает скрапер
- **Incapsula блокирует IP дата-центров** (с 29.12.2026: раннеры GitHub Actions, VDS 216.87.53.54, Oracle) — ответ «Request unsuccessful. Incapsula incident ID» с первого запроса, никакие настройки браузера не помогают. С домашнего IP тот же код проходит.
- Поэтому скрапер — контейнер `dtek` на сервере (`deploy/Dockerfile`, цикл `deploy/run.sh`, раз в `INTERVAL`=300 с; `--network host`, секреты в `/etc/dtek/env`, исходники в `/opt/dtek`). Chrome ходит на сайт через `DTEK_PROXY=socks5://127.0.0.1:1080`.
- Порт 1080 на сервере — обратный SSH-туннель с домашнего ПК: `deploy/windows/dtek-tunnel.ps1` (автозапуск `dtek-tunnel.vbs` в папке Автозагрузки, ключ `~/.ssh/dtek_tunnel`, лог `%LOCALAPPDATA%\dtek-tunnel.log`). Пользователь `dtektun` на сервере может только открыть этот порт (`restrict,port-forwarding,permitlisten`). **ПК выключен — график не обновляется** (в логе контейнера ошибки прокси).
- Обновить на сервере: скопировать `p.py publish.py schedule_image.py requirements.txt deploy/` в `/opt/dtek`, `docker build -f deploy/Dockerfile -t dtek-scraper .`, пересоздать контейнер (`docker run -d --name dtek --restart unless-stopped --network host --shm-size=512m --env-file /etc/dtek/env -v dtek_logs:/app/logs -v dtek_debug:/app/debug dtek-scraper:latest`).
- Workflow `dtek.yml` в GitHub **отключён** (`gh workflow enable dtek.yml` вернёт, но с IP GitHub сайт сейчас не отдаётся). Он ставил следующий запуск сам себе (`gh workflow run`), поэтому останавливается только отключением.
- **Скрапер** (`p.py`) открывает страницу в Chrome, определяет тип ответа (`SUCCESS`/`BLOCKED`/`UNKNOWN`) и достаёт `DisconSchedule.fact` из inline-скрипта. Формат данных и статусы часов описаны в навыке `dtek-schedule`, разбор блокировок Incapsula — в `diagnose-block`.
- **Публикация** (`publish.py`). Firebase перезаписывается при каждом проходе. Для Worker сначала сравнивается хеш `fact.data` с `GET /state`: совпал — только `/touch` (время проверки), иначе `/upload` картинок пачками по `BATCH` групп и затем `/commit` с метаданными. Именно `/commit` запускает рассылку, поэтому он должен идти последним.
- **Ошибки публикации не роняют запуск**: они только пишутся в лог, workflow остаётся зелёным. Незаданные секреты тоже дают лишь WARNING.
- **Worker** (`worker/src/index.js`) сам ничего не рисует и не парсит: отдаёт готовые PNG из KV. Маршруты: `/webhook` для Telegram (проверка `WEBHOOK_SECRET`), остальные — для скрапера (Bearer `UPLOAD_TOKEN`).

Ключи KV (binding `DTEK`):

| Ключ | Значение |
|---|---|
| `meta` | `{update, checked, hash, hashes: {группа: хеш}}` |
| `img:<группа>` | `[{ts, png(base64)}]` по дням |
| `sub:<chatId>` | `{groups: {группа: хеш последнего отправленного графика}}` |

Подписчик получает уведомление, когда хеш его группы в `sub:` отличается от `meta.hashes`. Поэтому изменение `_group_hash` в `publish.py` вызовет рассылку всем при следующем `/commit`.

## Что менять согласованно

- **Группы**: Worker содержит жёсткий список `GPV1.1`…`GPV60.1` (`GROUPS`), а Python берёт группы из данных сайта. Новая группа на сайте не появится в клавиатуре бота, пока её не добавят в `GROUPS`.
- **Статусы часов**: `COLORS` в `schedule_image.py` и `_CODES` в `publish.py`. Неизвестный статус на картинке рисуется как «свет есть», а в Firebase уходит как `m` (туда же попадают `maybe`, `mfirst`, `msecond`).
- **Формат `schedule/` в Firebase** (`день → "43_1" → 24 символа y/n/f/s/m`) читает внешний проект `svitlo-map`.

## Секреты

- Сервер: `/etc/dtek/env` (600) — `WORKER_URL`, `UPLOAD_TOKEN`, `FIREBASE_SECRET`, `DTEK_PROXY`, `INTERVAL`.
- GitHub Actions (сейчас не используется): `WORKER_URL`, `UPLOAD_TOKEN`, `FB` (передаётся в скрипт как `FIREBASE_SECRET`).
- Worker (`npx wrangler secret put …`): `TELEGRAM_BOT_TOKEN`, `WEBHOOK_SECRET`, `UPLOAD_TOKEN` (тот же, что в Actions).
