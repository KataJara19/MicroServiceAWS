#!/usr/bin/env bash
# Parte 5: validación en AWS (CRUD, datos en DynamoDB, persistencia, logs CloudWatch).
set -uo pipefail
source "$(dirname "$0")/config.sh" >/dev/null
GEN="$ROOT_DIR/aws/generated"
[ -f "$GEN/endpoints.env" ] || bash "$(dirname "$0")/05-ips.sh"
source "$GEN/endpoints.env"

bash "$ROOT_DIR/pruebas/test-apis.sh" "$USERS_URL" "$AUTH_URL" "$ORDERS_URL" "$PRODUCTS_URL"

echo; echo "=========== Registros guardados en DynamoDB ==========="
for t in users_table auth_table orders_table products_table; do
  echo "--- $t: $(aws dynamodb scan --table-name "$t" --select COUNT --query Count --output text) registros"
done

echo; echo "=========== Últimos logs en CloudWatch ==========="
for svc in users-api auth-api orders-api products-api; do
  echo "--- /ecs/kj-$svc"
  aws logs tail "/ecs/kj-$svc" --since 15m 2>/dev/null | tail -5
done
