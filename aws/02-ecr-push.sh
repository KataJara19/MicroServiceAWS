#!/usr/bin/env bash
# Parte 2: crear repositorios ECR, construir, etiquetar y subir las 4 imágenes.
set -euo pipefail
source "$(dirname "$0")/config.sh"

echo ">> Autenticando Docker contra ECR"
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$ECR_URI"

for entry in "${SERVICES[@]}"; do
  IFS=: read -r svc port table pk <<< "$entry"
  repo="${PREFIX}-${svc}"
  aws ecr describe-repositories --repository-names "$repo" >/dev/null 2>&1 \
    || aws ecr create-repository --repository-name "$repo" --image-scanning-configuration scanOnPush=true >/dev/null
  echo ">> [$svc] build + tag + push -> $ECR_URI/$repo:latest"
  docker build -t "$repo:latest" "$ROOT_DIR/$svc"
  docker tag "$repo:latest" "$ECR_URI/$repo:latest"
  docker push "$ECR_URI/$repo:latest"
  # CloudShell tiene poco espacio para Docker: se limpia después de cada imagen
  docker system prune -af >/dev/null; docker builder prune -af >/dev/null
done

echo ">> Imágenes disponibles en ECR:"
for entry in "${SERVICES[@]}"; do
  IFS=: read -r svc _ _ _ <<< "$entry"
  aws ecr describe-images --repository-name "${PREFIX}-${svc}" \
    --query 'imageDetails[].{repo:repositoryName,tags:join(`,`,imageTags),pushed:imagePushedAt}' --output table
done
