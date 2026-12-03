#!/usr/bin/env bash
# Prueba de persistencia: detiene la tarea de cada servicio, ECS crea una nueva
# y se comprueba que los datos siguen en DynamoDB.
set -euo pipefail
source "$(dirname "$0")/config.sh" >/dev/null

echo ">> Registros ANTES de reiniciar:"
for t in users_table auth_table orders_table products_table; do
  echo "   $t: $(aws dynamodb scan --table-name "$t" --select COUNT --query Count --output text)"
done

for svc in users-api auth-api orders-api products-api; do
  TASK=$(aws ecs list-tasks --cluster "$CLUSTER" --service-name "kj-$svc" --query 'taskArns[0]' --output text)
  aws ecs stop-task --cluster "$CLUSTER" --task "$TASK" --reason "Prueba de persistencia - Katalina Jaramillo" >/dev/null
  echo "   Tarea detenida: kj-$svc (${TASK##*/})"
done

echo ">> Esperando que ECS levante tareas nuevas..."
sleep 20
aws ecs wait services-stable --cluster "$CLUSTER" \
  --services kj-users-api kj-auth-api kj-orders-api kj-products-api
bash "$(dirname "$0")/05-ips.sh"
source "$ROOT_DIR/aws/generated/endpoints.env"

echo ">> Datos DESPUÉS de reiniciar (consultados por las APIs con IP nueva):"
echo "--- users";    curl -s "$USERS_URL/users"; echo
echo "--- auth";     curl -s "$AUTH_URL/auth/users"; echo
echo "--- orders";   curl -s "$ORDERS_URL/orders"; echo
echo "--- products"; curl -s "$PRODUCTS_URL/products"; echo
