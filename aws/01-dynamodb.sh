#!/usr/bin/env bash
# Parte 4 (Opción B): una tabla DynamoDB independiente por microservicio.
set -euo pipefail
source "$(dirname "$0")/config.sh"

for entry in "${SERVICES[@]}"; do
  IFS=: read -r svc port table pk <<< "$entry"
  if aws dynamodb describe-table --table-name "$table" >/dev/null 2>&1; then
    echo "   Tabla $table ya existe"
  else
    aws dynamodb create-table \
      --table-name "$table" \
      --attribute-definitions AttributeName="$pk",AttributeType=S \
      --key-schema AttributeName="$pk",KeyType=HASH \
      --billing-mode PAY_PER_REQUEST \
      --tags Key=Proyecto,Value=microservicios-kj Key=Autora,Value="Katalina Jaramillo" >/dev/null
    echo "   Tabla $table creada (clave de partición: $pk)"
  fi
done
for entry in "${SERVICES[@]}"; do
  IFS=: read -r svc port table pk <<< "$entry"
  aws dynamodb wait table-exists --table-name "$table"
done
aws dynamodb list-tables --output table
