# Скрапер ДТЭК на сервере (вместо GitHub Actions, чьи IP Incapsula блокирует).
# Chrome ходит на сайт через SOCKS-туннель с домашнего ПК (deploy/windows/dtek-tunnel.ps1),
# поэтому контейнер запускается с --network host и DTEK_PROXY=socks5://127.0.0.1:1080.
# Сборка из корня репозитория: docker build -f deploy/Dockerfile -t dtek-scraper .
FROM python:3.12-slim

RUN apt-get update \
 && apt-get install -y --no-install-recommends chromium chromium-driver fonts-dejavu-core tzdata \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt
COPY p.py publish.py schedule_image.py ./
COPY deploy/run.sh ./
RUN sed -i 's/\r$//' run.sh

ENV CHROME_BIN=/usr/bin/chromium \
    CHROMEDRIVER=/usr/bin/chromedriver \
    PYTHONIOENCODING=utf-8 \
    PYTHONUNBUFFERED=1 \
    TZ=Europe/Kyiv

CMD ["sh", "run.sh"]
