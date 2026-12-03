# Despliegue de Microservicios en AWS ECS con Fargate y DynamoDB

**Autora:** Katalina Jaramillo
**Actividad:** INTEGRADOR – Despliegue de Microservicios en AWS ECS con Fargate y Bases de Datos Administradas (versión 2)

Cuatro microservicios independientes en Python, Java, Go y JavaScript. En local corren con **Docker Compose + SQLite**. En la nube corren en **Amazon ECS con AWS Fargate**: las imágenes salen de **Amazon ECR** y los datos se guardan en **Amazon DynamoDB** (Opción B).

La API es una sola. La base de datos se elige con la variable de entorno `DB_ENGINE`:

| Entorno | `DB_ENGINE` | Base de datos |
|---|---|---|
| Local (Docker Compose) | `sqlite` | Archivo SQLite en un volumen Docker |
| AWS (ECS Fargate) | `dynamodb` | Tabla DynamoDB propia del servicio |

---

## 1. Arquitectura

```
                         LOCAL (Docker Compose)
  ┌─────────────┐ ┌─────────────┐ ┌─────────────┐ ┌──────────────┐
  │ users-api   │ │ auth-api    │ │ orders-api  │ │ products-api │
  │ Python:8000 │ │ Java:8001   │ │ Go:8002     │ │ Node.js:8003 │
  └──────┬──────┘ └──────┬──────┘ └──────┬──────┘ └──────┬───────┘
     users_data      auth_data      orders_data    products_data   ← 4 volúmenes
     (users.db)      (auth.db)      (orders.db)    (products.db)     SQLite

                               AWS
  docker build/push ──► Amazon ECR (kj-users-api, kj-auth-api, kj-orders-api, kj-products-api)
                                   │
                ┌──────────────────▼───────────────────┐
                │ ECS Cluster: kj-microservicios-cluster│  (Fargate, VPC por defecto,
                │  kj-users-api    ─► users_table       │   IP pública, SG kj-microservicios-sg
                │  kj-auth-api     ─► auth_table        │   puertos 8000-8003)
                │  kj-orders-api   ─► orders_table      │
                │  kj-products-api ─► products_table    │
                └──────────────────┬───────────────────┘
                   IAM task role por servicio (solo su tabla)
                   Logs ─► CloudWatch  /ecs/kj-<servicio>
```

| Microservicio | Lenguaje | Puerto | BD local | BD AWS (DynamoDB) | Clave de partición |
|---|---|---|---|---|---|
| Users API | Python (Flask + Gunicorn) | 8000 | `users.db` | `users_table` | `id` |
| Auth API | Java 17 (HttpServer + AWS SDK v2) | 8001 | `auth.db` | `auth_table` | `username` |
| Orders API | Go 1.24 (net/http + AWS SDK v2) | 8002 | `orders.db` | `orders_table` | `id` |
| Products API | JavaScript (Express + AWS SDK v3) | 8003 | `products.db` | `products_table` | `id` |

**Cada microservicio accede solo a su propia base de datos.** En AWS cada tarea tiene su propio rol IAM (`kj-<servicio>-task-role`), con permisos únicamente sobre el ARN de su tabla (ver `aws/iam/dynamodb-table-policy.template.json`). Si por ejemplo `users-api` intenta leer `orders_table`, AWS responde `AccessDeniedException`.

## 2. Estructura del repositorio

```
├── docker-compose.yml          # entorno local, 4 volúmenes
├── users-api/                  # Python  - app.py, requirements.txt, Dockerfile
├── auth-api/                   # Java    - pom.xml, src/..., Dockerfile
├── orders-api/                 # Go      - main.go, go.mod, Dockerfile
├── products-api/               # Node.js - server.js, package.json, Dockerfile
├── aws/
│   ├── config.sh               # región, cuenta, nombres
│   ├── 00-limpiar-anterior.sh  # borra un despliegue previo (pide confirmación)
│   ├── 01-dynamodb.sh          # crea las 4 tablas
│   ├── 02-ecr-push.sh          # repos ECR + build/tag/push
│   ├── 03-iam.sh               # rol de ejecución + 4 roles de tarea
│   ├── 04-ecs-deploy.sh        # clúster, SG, task definitions, 4 servicios Fargate
│   ├── 05-ips.sh               # IP pública de cada servicio
│   ├── 06-validar.sh           # pruebas CRUD + conteo en DynamoDB + logs CloudWatch
│   ├── 07-persistencia.sh      # detiene las tareas y comprueba que los datos siguen
│   ├── 99-eliminar-recursos.sh # borra todo al terminar
│   ├── desplegar-todo.sh       # 01 → 04 en orden
│   ├── iam/                    # políticas IAM
│   └── task-definitions/       # plantilla de definición de tarea
└── pruebas/test-apis.sh        # pruebas CRUD con curl (local o AWS)
```

## 3. Endpoints

| API | Método y ruta | Descripción |
|---|---|---|
| Todas | `GET /docs` | Documentación interactiva (Swagger UI) para probar los endpoints desde el navegador |
| Todas | `GET /openapi.json` | Especificación OpenAPI del servicio |
| Todas | `GET /` · `GET /health` | Info del servicio (autora, lenguaje, motor de BD) y estado |
| Users | `GET/POST /users` · `GET/PUT/DELETE /users/{id}` | CRUD de usuarios `{name, email}` |
| Auth | `POST /auth/register` · `POST /auth/login` | Registro y login `{username, password}` → token |
| Auth | `GET /auth/verify` (header `Authorization: Bearer <token>`) | Valida el token |
| Auth | `GET /auth/users` · `GET/PUT/DELETE /auth/users/{username}` | Gestión de cuentas (sin exponer contraseñas) |
| Orders | `GET/POST /orders` · `GET/PUT/DELETE /orders/{id}` | CRUD de pedidos `{user_id, product, quantity, total, status}` |
| Products | `GET/POST /products` · `GET/PUT/DELETE /products/{id}` | CRUD de productos `{name, price, stock}` |

Las contraseñas se guardan como hash SHA-256 con *salt* aleatorio.

## 4. Ejecución local (Parte 1)

Requisitos: Docker Desktop.

```bash
docker compose up -d --build
docker compose ps                      # los 4 contenedores "running"
bash pruebas/test-apis.sh              # pruebas CRUD contra localhost
docker volume ls | grep data           # users_data, auth_data, orders_data, products_data
```

Prueba de persistencia local: `docker compose down` y después `docker compose up -d`. Los datos siguen ahí porque viven en los volúmenes. `docker compose down -v` sí los borra.

## 5. Despliegue en AWS (Partes 2, 3 y 4)

Se puede hacer desde **AWS CloudShell** (ya trae AWS CLI, Docker y credenciales) o desde una PC con AWS CLI v2 configurado (`aws configure`) y Docker.

```bash
git clone https://github.com/<usuario>/microservicios-aws-katalina-jaramillo.git
cd microservicios-aws-katalina-jaramillo
export AWS_REGION=us-east-1

bash aws/00-limpiar-anterior.sh   # (opcional) si hay un despliegue anterior en la cuenta
bash aws/desplegar-todo.sh        # tablas → ECR → IAM → ECS Fargate
```

Qué hace cada paso:

1. **DynamoDB** (`01`): crea `users_table`, `auth_table`, `orders_table`, `products_table` en modo *on-demand*.
2. **ECR** (`02`): crea `kj-users-api`, `kj-auth-api`, `kj-orders-api` y `kj-products-api`, hace `docker login` con `aws ecr get-login-password` y sube cada imagen con `build`, `tag` y `push`.
3. **IAM** (`03`): crea `kj-ecsTaskExecutionRole` (para descargar de ECR y escribir en CloudWatch) y un rol de tarea por servicio con acceso exclusivo a su tabla.
4. **ECS** (`04`): crea el clúster `kj-microservicios-cluster` y el grupo de seguridad con los puertos 8000-8003 abiertos. Registra una definición de tarea por servicio, con `DB_ENGINE=dynamodb`, `DYNAMODB_TABLE`, `AWS_REGION` y `PORT`, y levanta 4 servicios Fargate con IP pública.

Al final se imprimen las URLs, por ejemplo `users-api http://3.85.x.x:8000`.

> **Nota CloudShell:** el espacio para Docker es limitado, por eso `02-ecr-push.sh` limpia las imágenes después de subir cada una. Si la imagen de Java no alcanza a compilar con Maven dentro de Docker, se puede compilar el JAR fuera de Docker (`mvn package` en `auth-api/`) y construir solo la etapa final del Dockerfile con ese JAR.

> En AWS no se usan llaves de acceso dentro de los contenedores. El SDK de cada lenguaje toma credenciales temporales del **rol de tarea** de ECS. No hay credenciales en el repositorio (`.gitignore` excluye `.env`, `.aws/`, `*.pem`).

## 6. Validación (Parte 5)

```bash
bash aws/06-validar.sh        # CRUD en las 4 APIs + registros en DynamoDB + logs CloudWatch
bash aws/07-persistencia.sh   # detiene las 4 tareas; ECS crea otras y los datos siguen
```

Qué revisar en la consola:
- **ECS → Clústeres → kj-microservicios-cluster → Servicios**: 4 servicios, tipo FARGATE, 1/1 tareas en ejecución.
- **DynamoDB → Tablas → Explorar elementos**: los registros creados por las pruebas.
- **CloudWatch → Grupos de registros → /ecs/kj-…**: los logs de cada API.
- **IAM → Roles → kj-…-task-role**: la política apunta solo a su tabla.

## 7. Eliminar recursos

```bash
bash aws/99-eliminar-recursos.sh   # pide escribir SI
```

## 8. Decisiones de diseño

- **DynamoDB en vez de RDS:** no hace falta administrar un servidor, red privada ni usuario y contraseña de base de datos. El acceso se controla con IAM por servicio, lo que cumple "cada microservicio accede exclusivamente a su base" y "no publicar credenciales".
- **IDs UUID** en lugar de autoincrementales, para que el mismo modelo sirva en SQLite y en DynamoDB.
- **Patrón repositorio** en cada API: una interfaz con dos implementaciones (SQLite y DynamoDB) elegidas por `DB_ENGINE`. Es un solo código y una sola imagen Docker para los dos entornos.
- **Fargate con IP pública** en la VPC por defecto: es la forma más simple de cumplir con el acceso externo a los 4 puertos sin un balanceador de carga.
