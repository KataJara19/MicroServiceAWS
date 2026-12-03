#!/usr/bin/env bash
# Elimina TODOS los recursos de este proyecto (prefijo kj-) para no generar costos.
set -uo pipefail
source "$(dirname "$0")/config.sh"

read -rp "Esto borra servicios ECS, clúster, repos ECR, tablas DynamoDB, roles IAM y logs de kj-. Escribe SI: " ok
[ "$ok" = "SI" ] || { echo "Cancelado"; exit 0; }

for entry in "${SERVICES[@]}"; do
  IFS=: read -r svc port table pk <<< "$entry"
  aws ecs update-service --cluster "$CLUSTER" --service "kj-$svc" --desired-count 0 >/dev/null 2>&1
  aws ecs delete-service --cluster "$CLUSTER" --service "kj-$svc" --force >/dev/null 2>&1 && echo "   servicio kj-$svc"
  for td in $(aws ecs list-task-definitions --family-prefix "kj-$svc" --query 'taskDefinitionArns[]' --output text); do
    aws ecs deregister-task-definition --task-definition "$td" >/dev/null
  done
  aws ecr delete-repository --repository-name "kj-$svc" --force >/dev/null 2>&1 && echo "   ECR kj-$svc"
  aws dynamodb delete-table --table-name "$table" >/dev/null 2>&1 && echo "   tabla $table"
  role="kj-$svc-task-role"
  for p in $(aws iam list-role-policies --role-name "$role" --query 'PolicyNames[]' --output text 2>/dev/null); do
    aws iam delete-role-policy --role-name "$role" --policy-name "$p"
  done
  aws iam delete-role --role-name "$role" >/dev/null 2>&1 && echo "   rol $role"
  aws logs delete-log-group --log-group-name "/ecs/kj-$svc" >/dev/null 2>&1 && echo "   logs /ecs/kj-$svc"
done

echo ">> Esperando que las tareas terminen antes de borrar clúster y grupo de seguridad..."
sleep 60
aws ecs delete-cluster --cluster "$CLUSTER" >/dev/null 2>&1 && echo "   clúster $CLUSTER"
aws iam detach-role-policy --role-name "$EXEC_ROLE" \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy 2>/dev/null
aws iam delete-role --role-name "$EXEC_ROLE" >/dev/null 2>&1 && echo "   rol $EXEC_ROLE"
SG_ID=$(aws ec2 describe-security-groups --filters Name=group-name,Values="$SG_NAME" --query 'SecurityGroups[0].GroupId' --output text)
[ "$SG_ID" != "None" ] && aws ec2 delete-security-group --group-id "$SG_ID" && echo "   SG $SG_ID"
echo ">> Recursos eliminados."
