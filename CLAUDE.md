# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Мониторинг графика отключений ДТЭК (Киевская обл., dtek-kem.com.ua): скрапер на Python публикует график в Telegram-бот на Cloudflare Worker и в Firebase для карты `svitlo-map` (отдельный проект). Комментарии и логи — на русском, тексты бота и картинок — на украинском.

## Команды

Тестов в проекте нет (`npm test` в `worker/` — заглушка).

```bash
python -m ruff check .          # линтер; в p.py десятки старых замечаний (в основном W293) — смотреть только на новые
gh workflow run dtek.yml        # запустить скрапер в GitHub Actions
gh run list --workflow dtek.yml # логи и debug/ лежат в артефакте `logs` (3 дня)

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
GitHub Actions: p.py --once (Selenium) → publish.py ─┬→ Firebase schedule/ → карта svitlo-map
                                                     └→ schedule_image.py (PNG) → Worker + KV → Telegram
```

- **Планирование.** Cron в GitHub срабатывает нерегулярно, поэтому каждый запуск `dtek.yml` через 15 минут сам ставит следующий (`gh workflow run`). `concurrency: dtek` не даёт им идти параллельно, а пауза внутри неё ограничивает частоту запросов к сайту (чаще — риск блокировки Incapsula). Чтобы остановить цикл, workflow надо отключить, а не просто отменить запуск.
- **Скрапер** (`p.py`) открывает страницу в Chrome, определяет тип ответа (`SUCCESS`/`BLOCKED`/`UNKNOWN`) и достаёт `DisconSchedule.fact` из inline-скрипта. Успех — только если график найден; после `BLOCKED` повторов в этом запуске нет. Слово `Incapsula` есть и на нормальной странице, поэтому блокировка определяется по `Request unsuccessful. Incapsula`. Формат данных и статусы часов описаны в навыке `dtek-schedule`, разбор блокировок Incapsula — в `diagnose-block`.
- **Публикация** (`publish.py`). Firebase перезаписывается при каждом проходе. Для Worker сначала сравнивается хеш `fact.data` с `GET /state`: совпал — только `/touch` (время проверки), иначе `/upload` картинок пачками по `BATCH` групп и затем `/commit` с метаданными. Именно `/commit` запускает рассылку, поэтому он должен идти последним.
- **Ошибки публикации не роняют запуск**: они только пишутся в лог, workflow остаётся зелёным. Незаданные секреты тоже дают лишь WARNING.
- **Worker** (`worker/src/index.js`) сам ничего не рисует и не парсит: отдаёт готовые PNG из KV. Маршруты: `/webhook` для Telegram (проверка `WEBHOOK_SECRET`), остальные — для скрапера (Bearer `UPLOAD_TOKEN`).

Ключи KV (binding `DTEK`):

| Ключ | Значение |
|---|---|
| `meta` | `{update, checked, checkedAt, hash, hashes: {группа: хеш}}`; `checkedAt` (мс) ставит Worker, старше часа — в подписи предупреждение |
| `img:<группа>` | `[{ts, png(base64)}]` по дням |
| `sub:<chatId>` | `{groups: {группа: хеш последнего отправленного графика}}` |

Подписчик получает уведомление, когда хеш его группы в `sub:` отличается от `meta.hashes`. Поэтому изменение `_group_hash` в `publish.py` вызовет рассылку всем при следующем `/commit`.

## Что менять согласованно

- **Группы**: Worker содержит жёсткий список `GPV1.1`…`GPV60.1` (`GROUPS`), а Python берёт группы из данных сайта. Новая группа на сайте не появится в клавиатуре бота, пока её не добавят в `GROUPS`.
- **Статусы часов**: `COLORS` в `schedule_image.py` и `_CODES` в `publish.py`. Неизвестный статус на картинке рисуется как «свет есть», а в Firebase уходит как `m` (туда же попадают `maybe`, `mfirst`, `msecond`).
- **Формат `schedule/` в Firebase** (`день → "43_1" → 24 символа y/n/f/s/m`) читает внешний проект `svitlo-map`.

## Секреты

- GitHub Actions: `WORKER_URL`, `UPLOAD_TOKEN`, `FB` (передаётся в скрипт как `FIREBASE_SECRET`).
- Worker (`npx wrangler secret put …`): `TELEGRAM_BOT_TOKEN`, `WEBHOOK_SECRET`, `UPLOAD_TOKEN` (тот же, что в Actions).
