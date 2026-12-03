"""
Users API (Python / Flask) - Puerto 8000
Autora: Katalina Jaramillo

CRUD de usuarios. La base de datos se elige con la variable de entorno DB_ENGINE:
  - DB_ENGINE=sqlite   -> SQLite (entorno local con Docker Compose)
  - DB_ENGINE=dynamodb -> Amazon DynamoDB (entorno AWS / ECS Fargate)
La misma API sirve para los dos entornos; solo cambia la capa de datos.
"""
import os
import sqlite3
import uuid
from datetime import datetime, timezone

from flask import Flask, jsonify, request

SERVICE = "users-api"
AUTHOR = "Katalina Jaramillo"
DB_ENGINE = os.getenv("DB_ENGINE", "sqlite").lower()
PORT = int(os.getenv("PORT", "8000"))


def now_iso():
    return datetime.now(timezone.utc).isoformat()


# ---------------------------------------------------------------- SQLite
class SQLiteRepo:
    def __init__(self, path):
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        self.path = path
        with self._conn() as c:
            c.execute(
                """CREATE TABLE IF NOT EXISTS users (
                       id TEXT PRIMARY KEY,
                       name TEXT NOT NULL,
                       email TEXT NOT NULL,
                       created_at TEXT NOT NULL)"""
            )

    def _conn(self):
        conn = sqlite3.connect(self.path)
        conn.row_factory = sqlite3.Row
        return conn

    def list(self):
        with self._conn() as c:
            return [dict(r) for r in c.execute("SELECT * FROM users ORDER BY created_at")]

    def get(self, uid):
        with self._conn() as c:
            r = c.execute("SELECT * FROM users WHERE id = ?", (uid,)).fetchone()
            return dict(r) if r else None

    def create(self, item):
        with self._conn() as c:
            c.execute(
                "INSERT INTO users (id, name, email, created_at) VALUES (?, ?, ?, ?)",
                (item["id"], item["name"], item["email"], item["created_at"]),
            )
        return item

    def update(self, uid, data):
        current = self.get(uid)
        if not current:
            return None
        current.update({k: v for k, v in data.items() if k in ("name", "email")})
        with self._conn() as c:
            c.execute("UPDATE users SET name = ?, email = ? WHERE id = ?",
                      (current["name"], current["email"], uid))
        return current

    def delete(self, uid):
        with self._conn() as c:
            return c.execute("DELETE FROM users WHERE id = ?", (uid,)).rowcount > 0


# -------------------------------------------------------------- DynamoDB
class DynamoRepo:
    def __init__(self, table_name, region, endpoint=None):
        import boto3  # solo se importa cuando se usa DynamoDB

        kwargs = {"region_name": region}
        if endpoint:
            kwargs["endpoint_url"] = endpoint
        self.table = boto3.resource("dynamodb", **kwargs).Table(table_name)

    def list(self):
        items, kwargs = [], {}
        while True:
            resp = self.table.scan(**kwargs)
            items.extend(resp.get("Items", []))
            if "LastEvaluatedKey" not in resp:
                break
            kwargs["ExclusiveStartKey"] = resp["LastEvaluatedKey"]
        return sorted(items, key=lambda i: i.get("created_at", ""))

    def get(self, uid):
        return self.table.get_item(Key={"id": uid}).get("Item")

    def create(self, item):
        self.table.put_item(Item=item)
        return item

    def update(self, uid, data):
        current = self.get(uid)
        if not current:
            return None
        current.update({k: v for k, v in data.items() if k in ("name", "email")})
        self.table.put_item(Item=current)
        return current

    def delete(self, uid):
        resp = self.table.delete_item(Key={"id": uid}, ReturnValues="ALL_OLD")
        return "Attributes" in resp


def build_repo():
    if DB_ENGINE == "dynamodb":
        return DynamoRepo(
            os.getenv("DYNAMODB_TABLE", "users_table"),
            os.getenv("AWS_REGION", "us-east-1"),
            os.getenv("DYNAMODB_ENDPOINT") or None,
        )
    return SQLiteRepo(os.getenv("SQLITE_PATH", "/data/users.db"))


app = Flask(__name__)
repo = build_repo()

DOCS_HTML = """<!doctype html><html><head><meta charset="utf-8"><title>Users API - Docs</title>
<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5/swagger-ui.css"></head>
<body><div id="swagger-ui"></div>
<script src="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5/swagger-ui-bundle.js"></script>
<script>SwaggerUIBundle({url: '/openapi.json', dom_id: '#swagger-ui'});</script></body></html>"""
OPENAPI_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "openapi.json")


@app.get("/docs")
def docs():
    return DOCS_HTML, 200, {"Content-Type": "text/html; charset=utf-8"}


@app.get("/openapi.json")
def openapi():
    with open(OPENAPI_PATH, encoding="utf-8") as f:
        return f.read(), 200, {"Content-Type": "application/json; charset=utf-8"}


@app.get("/")
def info():
    return jsonify(service=SERVICE, author=AUTHOR, language="Python",
                   db_engine=DB_ENGINE, status="ok")


@app.get("/health")
def health():
    return jsonify(status="ok", service=SERVICE)


@app.get("/users")
def list_users():
    return jsonify(repo.list())


@app.get("/users/<uid>")
def get_user(uid):
    user = repo.get(uid)
    return (jsonify(user), 200) if user else (jsonify(error="Usuario no encontrado"), 404)


@app.post("/users")
def create_user():
    data = request.get_json(silent=True) or {}
    if not data.get("name") or not data.get("email"):
        return jsonify(error="Los campos 'name' y 'email' son obligatorios"), 400
    item = {"id": str(uuid.uuid4()), "name": data["name"],
            "email": data["email"], "created_at": now_iso()}
    return jsonify(repo.create(item)), 201


@app.put("/users/<uid>")
def update_user(uid):
    data = request.get_json(silent=True) or {}
    user = repo.update(uid, data)
    return (jsonify(user), 200) if user else (jsonify(error="Usuario no encontrado"), 404)


@app.delete("/users/<uid>")
def delete_user(uid):
    if repo.delete(uid):
        return jsonify(message="Usuario eliminado", id=uid)
    return jsonify(error="Usuario no encontrado"), 404


if __name__ == "__main__":
    print(f"[{SERVICE}] Katalina Jaramillo - puerto {PORT} - motor de BD: {DB_ENGINE}", flush=True)
    app.run(host="0.0.0.0", port=PORT)
