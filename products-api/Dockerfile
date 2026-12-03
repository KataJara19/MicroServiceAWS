# Products API - JavaScript - Katalina Jaramillo
FROM node:20-slim

WORKDIR /app
# Herramientas de compilación por si better-sqlite3 no trae binario precompilado
RUN apt-get update && apt-get install -y --no-install-recommends python3 make g++ \
    && rm -rf /var/lib/apt/lists/*
COPY package*.json ./
RUN npm install --omit=dev
COPY server.js openapi.json ./

ENV PORT=8003 \
    DB_ENGINE=sqlite \
    SQLITE_PATH=/data/products.db
RUN mkdir -p /data
EXPOSE 8003
CMD ["node", "server.js"]
