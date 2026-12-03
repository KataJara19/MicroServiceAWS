#!/usr/bin/env bash
# Despliegue completo en orden - Katalina Jaramillo
set -euo pipefail
D="$(dirname "$0")"
bash "$D/01-dynamodb.sh"
bash "$D/02-ecr-push.sh"
bash "$D/03-iam.sh"
bash "$D/04-ecs-deploy.sh"
echo ">> Listo. Ahora ejecuta: bash aws/06-validar.sh"
