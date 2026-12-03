// Orders API (Go) - Puerto 8002
// Autora: Katalina Jaramillo
//
// CRUD de pedidos. La base de datos se elige con DB_ENGINE:
//
//	DB_ENGINE=sqlite   -> SQLite (local, Docker Compose)
//	DB_ENGINE=dynamodb -> Amazon DynamoDB (AWS, ECS Fargate)
package main

import (
	"context"
	"database/sql"
	_ "embed"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/config"
	"github.com/aws/aws-sdk-go-v2/feature/dynamodb/attributevalue"
	"github.com/aws/aws-sdk-go-v2/service/dynamodb"
	"github.com/aws/aws-sdk-go-v2/service/dynamodb/types"
	"github.com/google/uuid"
	_ "modernc.org/sqlite"
)

const (
	service = "orders-api"
	author  = "Katalina Jaramillo"
)

type Order struct {
	ID        string  `json:"id" dynamodbav:"id"`
	UserID    string  `json:"user_id" dynamodbav:"user_id"`
	Product   string  `json:"product" dynamodbav:"product"`
	Quantity  int     `json:"quantity" dynamodbav:"quantity"`
	Total     float64 `json:"total" dynamodbav:"total"`
	Status    string  `json:"status" dynamodbav:"status"`
	CreatedAt string  `json:"created_at" dynamodbav:"created_at"`
}

var errNotFound = errors.New("not found")

//go:embed openapi.json
var openapiSpec []byte

const docsHTML = `<!doctype html><html><head><meta charset="utf-8"><title>Orders API - Docs</title>
<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5/swagger-ui.css"></head>
<body><div id="swagger-ui"></div>
<script src="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5/swagger-ui-bundle.js"></script>
<script>SwaggerUIBundle({url: '/openapi.json', dom_id: '#swagger-ui'});</script></body></html>`

type Repo interface {
	List(ctx context.Context) ([]Order, error)
	Get(ctx context.Context, id string) (Order, error)
	Put(ctx context.Context, o Order) error
	Delete(ctx context.Context, id string) error
}

// ---------------------------------------------------------------- SQLite
type sqliteRepo struct{ db *sql.DB }

func newSQLite(path string) (*sqliteRepo, error) {
	_ = os.MkdirAll(filepath.Dir(path), 0o755)
	db, err := sql.Open("sqlite", path)
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	_, err = db.Exec(`CREATE TABLE IF NOT EXISTS orders (
		id TEXT PRIMARY KEY, user_id TEXT NOT NULL, product TEXT NOT NULL,
		quantity INTEGER NOT NULL, total REAL NOT NULL, status TEXT NOT NULL,
		created_at TEXT NOT NULL)`)
	return &sqliteRepo{db}, err
}

func (r *sqliteRepo) List(ctx context.Context) ([]Order, error) {
	rows, err := r.db.QueryContext(ctx, `SELECT id,user_id,product,quantity,total,status,created_at FROM orders ORDER BY created_at`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Order{}
	for rows.Next() {
		var o Order
		if err := rows.Scan(&o.ID, &o.UserID, &o.Product, &o.Quantity, &o.Total, &o.Status, &o.CreatedAt); err != nil {
			return nil, err
		}
		out = append(out, o)
	}
	return out, rows.Err()
}

func (r *sqliteRepo) Get(ctx context.Context, id string) (Order, error) {
	var o Order
	err := r.db.QueryRowContext(ctx, `SELECT id,user_id,product,quantity,total,status,created_at FROM orders WHERE id=?`, id).
		Scan(&o.ID, &o.UserID, &o.Product, &o.Quantity, &o.Total, &o.Status, &o.CreatedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return o, errNotFound
	}
	return o, err
}

func (r *sqliteRepo) Put(ctx context.Context, o Order) error {
	_, err := r.db.ExecContext(ctx, `INSERT OR REPLACE INTO orders (id,user_id,product,quantity,total,status,created_at) VALUES (?,?,?,?,?,?,?)`,
		o.ID, o.UserID, o.Product, o.Quantity, o.Total, o.Status, o.CreatedAt)
	return err
}

func (r *sqliteRepo) Delete(ctx context.Context, id string) error {
	res, err := r.db.ExecContext(ctx, `DELETE FROM orders WHERE id=?`, id)
	if err != nil {
		return err
	}
	if n, _ := res.RowsAffected(); n == 0 {
		return errNotFound
	}
	return nil
}

// -------------------------------------------------------------- DynamoDB
type dynamoRepo struct {
	client *dynamodb.Client
	table  string
}

func newDynamo(ctx context.Context, table string) (*dynamoRepo, error) {
	cfg, err := config.LoadDefaultConfig(ctx)
	if err != nil {
		return nil, err
	}
	client := dynamodb.NewFromConfig(cfg, func(o *dynamodb.Options) {
		if ep := os.Getenv("DYNAMODB_ENDPOINT"); ep != "" {
			o.BaseEndpoint = aws.String(ep)
		}
	})
	return &dynamoRepo{client, table}, nil
}

func (r *dynamoRepo) List(ctx context.Context) ([]Order, error) {
	out := []Order{}
	p := dynamodb.NewScanPaginator(r.client, &dynamodb.ScanInput{TableName: aws.String(r.table)})
	for p.HasMorePages() {
		page, err := p.NextPage(ctx)
		if err != nil {
			return nil, err
		}
		var batch []Order
		if err := attributevalue.UnmarshalListOfMaps(page.Items, &batch); err != nil {
			return nil, err
		}
		out = append(out, batch...)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].CreatedAt < out[j].CreatedAt })
	return out, nil
}

func (r *dynamoRepo) Get(ctx context.Context, id string) (Order, error) {
	var o Order
	res, err := r.client.GetItem(ctx, &dynamodb.GetItemInput{
		TableName: aws.String(r.table),
		Key:       map[string]types.AttributeValue{"id": &types.AttributeValueMemberS{Value: id}},
	})
	if err != nil {
		return o, err
	}
	if res.Item == nil {
		return o, errNotFound
	}
	err = attributevalue.UnmarshalMap(res.Item, &o)
	return o, err
}

func (r *dynamoRepo) Put(ctx context.Context, o Order) error {
	item, err := attributevalue.MarshalMap(o)
	if err != nil {
		return err
	}
	_, err = r.client.PutItem(ctx, &dynamodb.PutItemInput{TableName: aws.String(r.table), Item: item})
	return err
}

func (r *dynamoRepo) Delete(ctx context.Context, id string) error {
	res, err := r.client.DeleteItem(ctx, &dynamodb.DeleteItemInput{
		TableName:    aws.String(r.table),
		Key:          map[string]types.AttributeValue{"id": &types.AttributeValueMemberS{Value: id}},
		ReturnValues: types.ReturnValueAllOld,
	})
	if err != nil {
		return err
	}
	if len(res.Attributes) == 0 {
		return errNotFound
	}
	return nil
}

// ------------------------------------------------------------------ HTTP
func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func getenv(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

func main() {
	ctx := context.Background()
	engine := strings.ToLower(getenv("DB_ENGINE", "sqlite"))
	port := getenv("PORT", "8002")

	var repo Repo
	var err error
	if engine == "dynamodb" {
		repo, err = newDynamo(ctx, getenv("DYNAMODB_TABLE", "orders_table"))
	} else {
		repo, err = newSQLite(getenv("SQLITE_PATH", "/data/orders.db"))
	}
	if err != nil {
		log.Fatalf("[%s] error iniciando base de datos: %v", service, err)
	}

	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, 200, map[string]string{"service": service, "author": author, "language": "Go", "db_engine": engine, "status": "ok"})
	})
	mux.HandleFunc("GET /docs", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		_, _ = w.Write([]byte(docsHTML))
	})
	mux.HandleFunc("GET /openapi.json", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		_, _ = w.Write(openapiSpec)
	})
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, 200, map[string]string{"status": "ok", "service": service})
	})
	mux.HandleFunc("GET /orders", func(w http.ResponseWriter, r *http.Request) {
		list, err := repo.List(r.Context())
		if err != nil {
			writeJSON(w, 500, map[string]string{"error": err.Error()})
			return
		}
		writeJSON(w, 200, list)
	})
	mux.HandleFunc("GET /orders/{id}", func(w http.ResponseWriter, r *http.Request) {
		o, err := repo.Get(r.Context(), r.PathValue("id"))
		if errors.Is(err, errNotFound) {
			writeJSON(w, 404, map[string]string{"error": "Pedido no encontrado"})
			return
		} else if err != nil {
			writeJSON(w, 500, map[string]string{"error": err.Error()})
			return
		}
		writeJSON(w, 200, o)
	})
	mux.HandleFunc("POST /orders", func(w http.ResponseWriter, r *http.Request) {
		var o Order
		if err := json.NewDecoder(r.Body).Decode(&o); err != nil || o.UserID == "" || o.Product == "" || o.Quantity <= 0 {
			writeJSON(w, 400, map[string]string{"error": "Campos obligatorios: user_id, product, quantity (>0)"})
			return
		}
		o.ID = uuid.NewString()
		o.CreatedAt = time.Now().UTC().Format(time.RFC3339Nano)
		if o.Status == "" {
			o.Status = "pendiente"
		}
		if err := repo.Put(r.Context(), o); err != nil {
			writeJSON(w, 500, map[string]string{"error": err.Error()})
			return
		}
		writeJSON(w, 201, o)
	})
	mux.HandleFunc("PUT /orders/{id}", func(w http.ResponseWriter, r *http.Request) {
		current, err := repo.Get(r.Context(), r.PathValue("id"))
		if errors.Is(err, errNotFound) {
			writeJSON(w, 404, map[string]string{"error": "Pedido no encontrado"})
			return
		} else if err != nil {
			writeJSON(w, 500, map[string]string{"error": err.Error()})
			return
		}
		var in map[string]any
		_ = json.NewDecoder(r.Body).Decode(&in)
		if v, ok := in["user_id"].(string); ok {
			current.UserID = v
		}
		if v, ok := in["product"].(string); ok {
			current.Product = v
		}
		if v, ok := in["quantity"].(float64); ok {
			current.Quantity = int(v)
		}
		if v, ok := in["total"].(float64); ok {
			current.Total = v
		}
		if v, ok := in["status"].(string); ok {
			current.Status = v
		}
		if err := repo.Put(r.Context(), current); err != nil {
			writeJSON(w, 500, map[string]string{"error": err.Error()})
			return
		}
		writeJSON(w, 200, current)
	})
	mux.HandleFunc("DELETE /orders/{id}", func(w http.ResponseWriter, r *http.Request) {
		id := r.PathValue("id")
		err := repo.Delete(r.Context(), id)
		if errors.Is(err, errNotFound) {
			writeJSON(w, 404, map[string]string{"error": "Pedido no encontrado"})
			return
		} else if err != nil {
			writeJSON(w, 500, map[string]string{"error": err.Error()})
			return
		}
		writeJSON(w, 200, map[string]string{"message": "Pedido eliminado", "id": id})
	})

	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		mux.ServeHTTP(w, r)
		log.Printf("%s %s (%s)", r.Method, r.URL.Path, time.Since(start))
	})

	log.Printf("[%s] Katalina Jaramillo - puerto %s - motor de BD: %s", service, port, engine)
	log.Fatal(http.ListenAndServe(":"+port, handler))
}
