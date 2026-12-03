/**
 * Products API (JavaScript / Node.js + Express) - Puerto 8003
 * Autora: Katalina Jaramillo
 *
 * CRUD de productos. La base de datos se elige con DB_ENGINE:
 *   DB_ENGINE=sqlite   -> SQLite (local, Docker Compose)
 *   DB_ENGINE=dynamodb -> Amazon DynamoDB (AWS, ECS Fargate)
 */
const express = require("express");
const crypto = require("crypto");
const fs = require("fs");
const path = require("path");

const SERVICE = "products-api";
const AUTHOR = "Katalina Jaramillo";
const DB_ENGINE = (process.env.DB_ENGINE || "sqlite").toLowerCase();
const PORT = parseInt(process.env.PORT || "8003", 10);

// ---------------------------------------------------------------- SQLite
function sqliteRepo(file) {
  const Database = require("better-sqlite3");
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const db = new Database(file);
  db.exec(`CREATE TABLE IF NOT EXISTS products (
    id TEXT PRIMARY KEY, name TEXT NOT NULL, price REAL NOT NULL,
    stock INTEGER NOT NULL, created_at TEXT NOT NULL)`);
  return {
    list: async () => db.prepare("SELECT * FROM products ORDER BY created_at").all(),
    get: async (id) => db.prepare("SELECT * FROM products WHERE id = ?").get(id) || null,
    put: async (p) => {
      db.prepare(`INSERT OR REPLACE INTO products (id, name, price, stock, created_at)
                  VALUES (@id, @name, @price, @stock, @created_at)`).run(p);
      return p;
    },
    remove: async (id) => db.prepare("DELETE FROM products WHERE id = ?").run(id).changes > 0,
  };
}

// -------------------------------------------------------------- DynamoDB
function dynamoRepo(table) {
  const { DynamoDBClient } = require("@aws-sdk/client-dynamodb");
  const {
    DynamoDBDocumentClient, ScanCommand, GetCommand, PutCommand, DeleteCommand,
  } = require("@aws-sdk/lib-dynamodb");
  const cfg = { region: process.env.AWS_REGION || "us-east-1" };
  if (process.env.DYNAMODB_ENDPOINT) cfg.endpoint = process.env.DYNAMODB_ENDPOINT;
  const doc = DynamoDBDocumentClient.from(new DynamoDBClient(cfg));
  return {
    list: async () => {
      const items = [];
      let ExclusiveStartKey;
      do {
        const r = await doc.send(new ScanCommand({ TableName: table, ExclusiveStartKey }));
        items.push(...(r.Items || []));
        ExclusiveStartKey = r.LastEvaluatedKey;
      } while (ExclusiveStartKey);
      return items.sort((a, b) => (a.created_at || "").localeCompare(b.created_at || ""));
    },
    get: async (id) => (await doc.send(new GetCommand({ TableName: table, Key: { id } }))).Item || null,
    put: async (p) => {
      await doc.send(new PutCommand({ TableName: table, Item: p }));
      return p;
    },
    remove: async (id) => {
      const r = await doc.send(new DeleteCommand({ TableName: table, Key: { id }, ReturnValues: "ALL_OLD" }));
      return !!r.Attributes;
    },
  };
}

const repo = DB_ENGINE === "dynamodb"
  ? dynamoRepo(process.env.DYNAMODB_TABLE || "products_table")
  : sqliteRepo(process.env.SQLITE_PATH || "/data/products.db");

const app = express();
app.use(express.json());
app.use((req, res, next) => {
  res.on("finish", () => console.log(`${req.method} ${req.originalUrl} -> ${res.statusCode}`));
  next();
});

const wrap = (fn) => (req, res) => fn(req, res).catch((e) => {
  console.error(e);
  res.status(500).json({ error: e.message });
});

app.get("/", (req, res) => res.json({
  service: SERVICE, author: AUTHOR, language: "JavaScript", db_engine: DB_ENGINE, status: "ok",
}));
const DOCS_HTML = `<!doctype html><html><head><meta charset="utf-8"><title>Products API - Docs</title>
<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5/swagger-ui.css"></head>
<body><div id="swagger-ui"></div>
<script src="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5/swagger-ui-bundle.js"></script>
<script>SwaggerUIBundle({url: '/openapi.json', dom_id: '#swagger-ui'});</script></body></html>`;
app.get("/docs", (req, res) => res.type("html").send(DOCS_HTML));
app.get("/openapi.json", (req, res) => res.sendFile(path.join(__dirname, "openapi.json")));
app.get("/health",(req, res) => res.json({ status: "ok", service: SERVICE }));

app.get("/products", wrap(async (req, res) => res.json(await repo.list())));

app.get("/products/:id", wrap(async (req, res) => {
  const p = await repo.get(req.params.id);
  return p ? res.json(p) : res.status(404).json({ error: "Producto no encontrado" });
}));

app.post("/products", wrap(async (req, res) => {
  const { name, price, stock } = req.body || {};
  if (!name || price === undefined || isNaN(Number(price))) {
    return res.status(400).json({ error: "Campos obligatorios: name, price (numérico)" });
  }
  const p = {
    id: crypto.randomUUID(), name, price: Number(price),
    stock: Number.isInteger(Number(stock)) ? Number(stock) : 0,
    created_at: new Date().toISOString(),
  };
  res.status(201).json(await repo.put(p));
}));

app.put("/products/:id", wrap(async (req, res) => {
  const p = await repo.get(req.params.id);
  if (!p) return res.status(404).json({ error: "Producto no encontrado" });
  const { name, price, stock } = req.body || {};
  if (name !== undefined) p.name = name;
  if (price !== undefined) p.price = Number(price);
  if (stock !== undefined) p.stock = Number(stock);
  res.json(await repo.put(p));
}));

app.delete("/products/:id", wrap(async (req, res) => {
  const ok = await repo.remove(req.params.id);
  return ok
    ? res.json({ message: "Producto eliminado", id: req.params.id })
    : res.status(404).json({ error: "Producto no encontrado" });
}));

app.listen(PORT, "0.0.0.0", () => {
  console.log(`[${SERVICE}] Katalina Jaramillo - puerto ${PORT} - motor de BD: ${DB_ENGINE}`);
});
