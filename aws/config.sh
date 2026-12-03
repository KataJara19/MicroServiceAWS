#!/usr/bin/env bash
# Configuración común del despliegue - Katalina Jaramillo
# Se puede ejecutar desde AWS CloudShell o desde una PC con AWS CLI v2 + Docker.

export AWS_REGION="${AWS_REGION:-us-east-1}"
export AWS_DEFAULT_REGION="$AWS_REGION"
export ACCOUNT_ID="${ACCOUNT_ID:-$(aws sts get-caller-identity --query Account --output text)}"
export PREFIX="kj"                                   # Katalina Jaramillo
export CLUSTER="kj-microservicios-cluster"
export SG_NAME="kj-microservicios-sg"
export EXEC_ROLE="kj-ecsTaskExecutionRole"
export ECR_URI="${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"

# servicio:puerto:tabla:clave_de_particion
export SERVICES=(
  "users-api:8000:users_table:id"
  "auth-api:8001:auth_table:username"
  "orders-api:8002:orders_table:id"
  "products-api:8003:products_table:id"
)

# Raíz del repositorio (carpeta padre de aws/)
export ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo ">> Cuenta: $ACCOUNT_ID | Región: $AWS_REGION | Clúster: $CLUSTER"
