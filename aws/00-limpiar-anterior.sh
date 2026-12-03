#!/usr/bin/env bash
# Borra el despliegue ANTERIOR (versión 1, sin prefijo kj-) antes de desplegar esta versión.
# Solo toca recursos con estos nombres; no borra otras tablas, repos ni grupos de seguridad.
set -uo pipefail
export AWS_REGION="${AWS_REGION:-us-east-1}"; export AWS_DEFAULT_REGION="$AWS_REGION"
OLD_CLUSTER="${OLD_CLUSTER:-microservicios-cluster}"
OLD_SG="${OLD_SG:-microservicios-sg}"
SVCS="users-api auth-api orders-api products-api"
TABLES="users_table auth_table orders_table products_table"

echo "Se borrará en $AWS_REGION: clúster $OLD_CLUSTER y sus servicios, repos ECR ($SVCS),"
echo "tablas ($TABLES), roles *-api-task-role y ecsTaskExecutionRole, SG $OLD_SG y logs /ecs/<servicio>."
read -rp "No se puede deshacer. Escribe SI: " ok
[ "$ok" = "SI" ] || { echo "Cancelado"; exit 0; }

for s in $SVCS; do
  aws ecs update-service --cluster "$OLD_CLUSTER" --service "$s" --desired-count 0 >/dev/null 2>&1
  aws ecs delete-service --cluster "$OLD_CLUSTER" --service "$s" --force >/dev/null 2>&1 && echo "   servicio $s"
  for td in $(aws ecs list-task-definitions --family-prefix "$s" --query 'taskDefinitionArns[]' --output text); do
    aws ecs deregister-task-definition --task-definition "$td" >/dev/null
  done
  aws ecr delete-repository --repository-name "$s" --force >/dev/null 2>&1 && echo "   ECR $s"
  aws logs delete-log-group --log-group-name "/ecs/$s" >/dev/null 2>&1 && echo "   logs /ecs/$s"
  role="$s-task-role"
  for p in $(aws iam list-role-policies --role-name "$role" --query 'PolicyNames[]' --output text 2>/dev/null); do
    aws iam delete-role-policy --role-name "$role" --policy-name "$p"; done
  for p in $(aws iam list-attached-role-policies --role-name "$role" --query 'AttachedPolicies[].PolicyArn' --output text 2>/dev/null); do
    aws iam detach-role-policy --role-name "$role" --policy-arn "$p"; done
  aws iam delete-role --role-name "$role" >/dev/null 2>&1 && echo "   rol $role"
done
for t in $TABLES; do aws dynamodb delete-table --table-name "$t" >/dev/null 2>&1 && echo "   tabla $t"; done
for p in $(aws iam list-attached-role-policies --role-name ecsTaskExecutionRole --query 'AttachedPolicies[].PolicyArn' --output text 2>/dev/null); do
  aws iam detach-role-policy --role-name ecsTaskExecutionRole --policy-arn "$p"; done
for p in $(aws iam list-role-policies --role-name ecsTaskExecutionRole --query 'PolicyNames[]' --output text 2>/dev/null); do
  aws iam delete-role-policy --role-name ecsTaskExecutionRole --policy-name "$p"; done
aws iam delete-role --role-name ecsTaskExecutionRole >/dev/null 2>&1 && echo "   rol ecsTaskExecutionRole"

echo ">> Esperando que se detengan las tareas..."
for i in $(seq 1 24); do
  n=$(aws ecs list-tasks --cluster "$OLD_CLUSTER" --query 'length(taskArns)' --output text 2>/dev/null || echo 0)
  [ "$n" = "0" ] && break; sleep 10
done
aws ecs delete-cluster --cluster "$OLD_CLUSTER" >/dev/null 2>&1 && echo "   clúster $OLD_CLUSTER"
for i in $(seq 1 12); do
  SG=$(aws ec2 describe-security-groups --filters Name=group-name,Values="$OLD_SG" --query 'SecurityGroups[0].GroupId' --output text)
  [ "$SG" = "None" ] && break
  aws ec2 delete-security-group --group-id "$SG" 2>/dev/null && { echo "   SG $OLD_SG"; break; }
  sleep 15   # las interfaces de red de Fargate tardan en liberarse
done
for t in $TABLES; do aws dynamodb wait table-not-exists --table-name "$t" 2>/dev/null; done
echo ">> Limpieza terminada."
