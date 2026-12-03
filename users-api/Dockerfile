# Users API - Python - Katalina Jaramillo
FROM python:3.12-slim

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app.py openapi.json ./

ENV PORT=8000 \
    DB_ENGINE=sqlite \
    SQLITE_PATH=/data/users.db \
    PYTHONUNBUFFERED=1

RUN mkdir -p /data
EXPOSE 8000
CMD ["sh", "-c", "gunicorn -w 2 -b 0.0.0.0:${PORT} --access-logfile - app:app"]
