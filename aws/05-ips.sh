#!/usr/bin/env bash
# Muestra la IP pública de cada servicio Fargate y genera aws/generated/endpoints.env
set -euo pipefail
source "$(dirname "$0")/config.sh" >/dev/null
GEN="$ROOT_DIR/aws/generated"; mkdir -p "$GEN"; : > "$GEN/endpoints.env"

for entry in "${SERVICES[@]}"; do
  IFS=: read -r svc port table pk <<< "$entry"
  TASK=$(aws ecs list-tasks --cluster "$CLUSTER" --service-name "kj-$svc" --desired-status RUNNING \
    --query 'taskArns[0]' --output text)
  ENI=$(aws ecs describe-tasks --cluster "$CLUSTER" --tasks "$TASK" \
    --query "tasks[0].attachments[0].details[?name=='networkInterfaceId'].value" --output text)
  IP=$(aws ec2 describe-network-interfaces --network-interface-ids "$ENI" \
    --query 'NetworkInterfaces[0].Association.PublicIp' --output text)
  VAR=$(echo "${svc%-api}" | tr '[:lower:]' '[:upper:]')_URL
  echo "$VAR=http://$IP:$port" >> "$GEN/endpoints.env"
  printf "   %-13s http://%s:%s\n" "$svc" "$IP" "$port"
done
echo ">> Guardado en aws/generated/endpoints.env"
