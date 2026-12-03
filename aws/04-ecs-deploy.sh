#!/usr/bin/env bash
# Parte 3: clúster ECS, grupo de seguridad, definiciones de tarea y 4 servicios Fargate.
set -euo pipefail
source "$(dirname "$0")/config.sh"
GEN="$ROOT_DIR/aws/generated"; mkdir -p "$GEN"

echo ">> Clúster ECS"
aws ecs create-cluster --cluster-name "$CLUSTER" \
  --tags key=Autora,value="Katalina Jaramillo" >/dev/null

echo ">> Red: VPC por defecto y subredes públicas"
VPC_ID=$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text)
SUBNETS=$(aws ec2 describe-subnets --filters Name=vpc-id,Values="$VPC_ID" Name=default-for-az,Values=true \
  --query 'Subnets[].SubnetId' --output text | tr '\t' ',')
echo "   VPC=$VPC_ID  Subredes=$SUBNETS"

echo ">> Grupo de seguridad (puertos 8000-8003 abiertos para acceso externo)"
SG_ID=$(aws ec2 describe-security-groups --filters Name=group-name,Values="$SG_NAME" Name=vpc-id,Values="$VPC_ID" \
  --query 'SecurityGroups[0].GroupId' --output text)
if [ "$SG_ID" = "None" ]; then
  SG_ID=$(aws ec2 create-security-group --group-name "$SG_NAME" \
    --description "Microservicios Katalina Jaramillo - puertos 8000-8003" --vpc-id "$VPC_ID" \
    --query GroupId --output text)
  aws ec2 authorize-security-group-ingress --group-id "$SG_ID" \
    --ip-permissions '[{"IpProtocol":"tcp","FromPort":8000,"ToPort":8003,"IpRanges":[{"CidrIp":"0.0.0.0/0","Description":"APIs Katalina Jaramillo"}]}]' >/dev/null
fi
echo "   SG=$SG_ID"

echo ">> Grupos de logs en CloudWatch"
for entry in "${SERVICES[@]}"; do
  IFS=: read -r svc _ _ _ <<< "$entry"
  aws logs create-log-group --log-group-name "/ecs/kj-$svc" 2>/dev/null && \
    aws logs put-retention-policy --log-group-name "/ecs/kj-$svc" --retention-in-days 7
  echo "   /ecs/kj-$svc"
done

for entry in "${SERVICES[@]}"; do
  IFS=: read -r svc port table pk <<< "$entry"
  mem=512; [ "$svc" = "auth-api" ] && mem=1024   # Java necesita un poco más de memoria
  sed -e "s/__SERVICE__/$svc/g" -e "s/__PORT__/$port/g" -e "s/__TABLE__/$table/g" \
      -e "s/__REGION__/$AWS_REGION/g" -e "s/__ACCOUNT_ID__/$ACCOUNT_ID/g" -e "s/__MEMORY__/$mem/g" \
      "$ROOT_DIR/aws/task-definitions/task-definition.template.json" > "$GEN/$svc-task.json"

  echo ">> [$svc] registrando definición de tarea"
  TD_ARN=$(aws ecs register-task-definition --cli-input-json "file://$GEN/$svc-task.json" \
    --query 'taskDefinition.taskDefinitionArn' --output text)

  STATUS=$(aws ecs describe-services --cluster "$CLUSTER" --services "kj-$svc" \
    --query 'services[0].status' --output text 2>/dev/null || echo None)
  if [ "$STATUS" = "ACTIVE" ]; then
    aws ecs update-service --cluster "$CLUSTER" --service "kj-$svc" --task-definition "$TD_ARN" \
      --force-new-deployment >/dev/null
    echo "   Servicio kj-$svc actualizado"
  else
    aws ecs create-service --cluster "$CLUSTER" --service-name "kj-$svc" \
      --task-definition "$TD_ARN" --desired-count 1 --launch-type FARGATE \
      --network-configuration "awsvpcConfiguration={subnets=[$SUBNETS],securityGroups=[$SG_ID],assignPublicIp=ENABLED}" >/dev/null
    echo "   Servicio kj-$svc creado (Fargate)"
  fi
done

echo ">> Esperando a que los 4 servicios estén estables (2-4 min)..."
aws ecs wait services-stable --cluster "$CLUSTER" \
  --services kj-users-api kj-auth-api kj-orders-api kj-products-api
aws ecs describe-services --cluster "$CLUSTER" \
  --services kj-users-api kj-auth-api kj-orders-api kj-products-api \
  --query 'services[].{servicio:serviceName,estado:status,deseadas:desiredCount,corriendo:runningCount,tipo:launchType}' \
  --output table
bash "$(dirname "$0")/05-ips.sh"
