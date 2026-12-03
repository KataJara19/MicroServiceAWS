#!/usr/bin/env bash
# Roles IAM:
#  - kj-ecsTaskExecutionRole: ECS descarga imágenes de ECR y escribe logs en CloudWatch.
#  - kj-<servicio>-task-role: un rol por microservicio con permiso SOLO sobre su tabla.
set -euo pipefail
source "$(dirname "$0")/config.sh"
IAM_DIR="$ROOT_DIR/aws/iam"
GEN="$ROOT_DIR/aws/generated"; mkdir -p "$GEN"

if ! aws iam get-role --role-name "$EXEC_ROLE" >/dev/null 2>&1; then
  aws iam create-role --role-name "$EXEC_ROLE" \
    --assume-role-policy-document "file://$IAM_DIR/ecs-tasks-trust-policy.json" >/dev/null
  aws iam attach-role-policy --role-name "$EXEC_ROLE" \
    --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
  echo "   Rol $EXEC_ROLE creado"
fi

for entry in "${SERVICES[@]}"; do
  IFS=: read -r svc port table pk <<< "$entry"
  role="${PREFIX}-${svc}-task-role"
  sed -e "s/__REGION__/$AWS_REGION/g" -e "s/__ACCOUNT_ID__/$ACCOUNT_ID/g" -e "s/__TABLE__/$table/g" \
    "$IAM_DIR/dynamodb-table-policy.template.json" > "$GEN/$svc-policy.json"
  aws iam get-role --role-name "$role" >/dev/null 2>&1 || \
    aws iam create-role --role-name "$role" \
      --assume-role-policy-document "file://$IAM_DIR/ecs-tasks-trust-policy.json" >/dev/null
  aws iam put-role-policy --role-name "$role" --policy-name "${PREFIX}-${svc}-dynamodb-${table}" \
    --policy-document "file://$GEN/$svc-policy.json"
  echo "   Rol $role -> acceso exclusivo a la tabla $table"
done
echo ">> Esperando 10 s a que IAM propague los roles..."; sleep 10
