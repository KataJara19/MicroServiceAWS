#!/usr/bin/env bash
# Pruebas CRUD de las 4 APIs - Katalina Jaramillo
# Local:  bash pruebas/test-apis.sh
# AWS:    bash pruebas/test-apis.sh http://IP:8000 http://IP:8001 http://IP:8002 http://IP:8003
U="${1:-http://localhost:8000}"; A="${2:-http://localhost:8001}"
O="${3:-http://localhost:8002}"; P="${4:-http://localhost:8003}"
J='Content-Type: application/json'
id() { python3 -c 'import sys,json;print(json.load(sys.stdin)["id"])' 2>/dev/null || sed -E 's/.*"id":"([^"]+)".*/\1/'; }

echo "=========== USERS API (Python) $U"
curl -s "$U/"; echo
UID_=$(curl -s -X POST "$U/users" -H "$J" -d '{"name":"Katalina Jaramillo","email":"katalina.jaramillo@example.com"}' | id)
echo "Creado usuario: $UID_"
curl -s -X PUT "$U/users/$UID_" -H "$J" -d '{"email":"kjaramillo@example.com"}'; echo
curl -s "$U/users"; echo

echo "=========== AUTH API (Java) $A"
curl -s "$A/"; echo
curl -s -X POST "$A/auth/register" -H "$J" -d '{"username":"katalina","password":"Katalina2026"}'; echo
TOKEN=$(curl -s -X POST "$A/auth/login" -H "$J" -d '{"username":"katalina","password":"Katalina2026"}' \
  | sed -E 's/.*"token":"([^"]+)".*/\1/')
echo "Token: $TOKEN"
curl -s "$A/auth/verify" -H "Authorization: Bearer $TOKEN"; echo
curl -s -X POST "$A/auth/login" -H "$J" -d '{"username":"katalina","password":"mala"}'; echo
curl -s "$A/auth/users"; echo

echo "=========== ORDERS API (Go) $O"
curl -s "$O/"
OID=$(curl -s -X POST "$O/orders" -H "$J" -d "{\"user_id\":\"$UID_\",\"product\":\"Laptop\",\"quantity\":2,\"total\":1799.80}" | id)
echo "Creado pedido: $OID"
curl -s -X PUT "$O/orders/$OID" -H "$J" -d '{"status":"enviado"}'
curl -s "$O/orders"

echo "=========== PRODUCTS API (JavaScript) $P"
curl -s "$P/"; echo
PID_=$(curl -s -X POST "$P/products" -H "$J" -d '{"name":"Mouse inalámbrico","price":25.5,"stock":40}' | id)
echo "Creado producto: $PID_"
curl -s -X PUT "$P/products/$PID_" -H "$J" -d '{"stock":35}'; echo
curl -s "$P/products"; echo
curl -s -X POST "$P/products" -H "$J" -d '{"name":"Teclado","price":45,"stock":10}' >/dev/null
TMP=$(curl -s -X POST "$P/products" -H "$J" -d '{"name":"Producto temporal","price":1}' | id)
echo "DELETE de prueba:"; curl -s -X DELETE "$P/products/$TMP"; echo
