package com.katalinajaramillo.auth;

import com.google.gson.Gson;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.*;
import java.util.concurrent.Executors;

/**
 * Auth API (Java) - Puerto 8001
 * Autora: Katalina Jaramillo
 *
 * Registro, login y verificación de token. La base de datos se elige con DB_ENGINE:
 *   DB_ENGINE=sqlite   -> SQLite (local, Docker Compose)
 *   DB_ENGINE=dynamodb -> Amazon DynamoDB (AWS, ECS Fargate)
 *
 * Endpoints:
 *   GET    /                  info del servicio
 *   GET    /health            estado
 *   POST   /auth/register     {"username","password"}
 *   POST   /auth/login        {"username","password"} -> token
 *   GET    /auth/verify       header Authorization: Bearer <token>
 *   GET    /auth/users        lista de cuentas (sin contraseñas)
 *   PUT    /auth/users/{u}    {"password"} cambia contraseña
 *   DELETE /auth/users/{u}    elimina cuenta
 */
public class AuthApi {

    static final String SERVICE = "auth-api";
    static final String AUTHOR = "Katalina Jaramillo";
    static final Gson GSON = new Gson();
    static final SecureRandom RANDOM = new SecureRandom();

    static AuthRepository repo;
    static String engine;

    public static void main(String[] args) throws Exception {
        engine = env("DB_ENGINE", "sqlite").toLowerCase();
        int port = Integer.parseInt(env("PORT", "8001"));

        repo = engine.equals("dynamodb")
                ? new DynamoAuthRepository(env("DYNAMODB_TABLE", "auth_table"), env("AWS_REGION", "us-east-1"),
                        System.getenv("DYNAMODB_ENDPOINT"))
                : new SqliteAuthRepository(env("SQLITE_PATH", "/data/auth.db"));

        HttpServer server = HttpServer.create(new InetSocketAddress("0.0.0.0", port), 0);
        server.createContext("/", AuthApi::handle);
        server.setExecutor(Executors.newFixedThreadPool(8));
        server.start();
        System.out.printf("[%s] Katalina Jaramillo - puerto %d - motor de BD: %s%n", SERVICE, port, engine);
    }

    static String env(String k, String def) {
        String v = System.getenv(k);
        return (v == null || v.isBlank()) ? def : v;
    }

    static void handle(HttpExchange ex) throws IOException {
        String method = ex.getRequestMethod();
        String path = ex.getRequestURI().getPath().replaceAll("/+$", "");
        if (path.isEmpty()) path = "/";
        int status = 500;
        try {
            if (method.equals("GET") && path.equals("/docs")) {
                status = 200;
                sendRaw(ex, 200, "text/html; charset=utf-8", DOCS_HTML.getBytes(StandardCharsets.UTF_8));
                return;
            }
            if (method.equals("GET") && path.equals("/openapi.json")) {
                status = 200;
                try (var in = AuthApi.class.getResourceAsStream("/openapi.json")) {
                    sendRaw(ex, 200, "application/json; charset=utf-8", in.readAllBytes());
                }
                return;
            }
            Object[] r = route(method, path, ex);
            status = (int) r[0];
            send(ex, status, r[1]);
        } catch (Exception e) {
            e.printStackTrace();
            send(ex, 500, Map.of("error", String.valueOf(e.getMessage())));
        } finally {
            System.out.printf("%s %s -> %d%n", method, path, status);
        }
    }

    static Object[] route(String method, String path, HttpExchange ex) throws Exception {
        if (method.equals("GET") && path.equals("/")) {
            Map<String, String> m = new LinkedHashMap<>();
            m.put("service", SERVICE);
            m.put("author", AUTHOR);
            m.put("language", "Java");
            m.put("db_engine", engine);
            m.put("status", "ok");
            return new Object[]{200, m};
        }
        if (method.equals("GET") && path.equals("/health")) {
            return new Object[]{200, Map.of("status", "ok", "service", SERVICE)};
        }
        if (method.equals("POST") && path.equals("/auth/register")) {
            JsonObject b = body(ex);
            String u = str(b, "username"), p = str(b, "password");
            if (u == null || p == null || p.length() < 4) {
                return new Object[]{400, Map.of("error", "Campos obligatorios: username, password (min. 4 caracteres)")};
            }
            if (repo.find(u) != null) return new Object[]{409, Map.of("error", "El usuario ya existe")};
            String salt = randomHex(16);
            Map<String, String> acc = new LinkedHashMap<>();
            acc.put("username", u);
            acc.put("salt", salt);
            acc.put("password_hash", sha256(salt + p));
            acc.put("token", "");
            acc.put("created_at", Instant.now().toString());
            repo.save(acc);
            return new Object[]{201, Map.of("message", "Usuario registrado", "username", u)};
        }
        if (method.equals("POST") && path.equals("/auth/login")) {
            JsonObject b = body(ex);
            String u = str(b, "username"), p = str(b, "password");
            Map<String, String> acc = u == null ? null : repo.find(u);
            if (acc == null || p == null || !sha256(acc.get("salt") + p).equals(acc.get("password_hash"))) {
                return new Object[]{401, Map.of("error", "Credenciales inválidas")};
            }
            String token = randomHex(32);
            acc.put("token", token);
            acc.put("last_login", Instant.now().toString());
            repo.save(acc);
            return new Object[]{200, Map.of("message", "Login exitoso", "username", u, "token", token)};
        }
        if (method.equals("GET") && path.equals("/auth/verify")) {
            String h = ex.getRequestHeaders().getFirst("Authorization");
            String token = (h != null && h.startsWith("Bearer ")) ? h.substring(7).trim() : null;
            if (token != null && !token.isEmpty()) {
                for (Map<String, String> acc : repo.list()) {
                    if (token.equals(acc.get("token"))) {
                        return new Object[]{200, Map.of("valid", true, "username", acc.get("username"))};
                    }
                }
            }
            return new Object[]{401, Map.of("valid", false, "error", "Token inválido")};
        }
        if (method.equals("GET") && path.equals("/auth/users")) {
            List<Map<String, String>> out = new ArrayList<>();
            for (Map<String, String> acc : repo.list()) out.add(publicView(acc));
            out.sort(Comparator.comparing(a -> a.getOrDefault("created_at", "")));
            return new Object[]{200, out};
        }
        if (path.startsWith("/auth/users/")) {
            String u = path.substring("/auth/users/".length());
            Map<String, String> acc = repo.find(u);
            if (acc == null) return new Object[]{404, Map.of("error", "Usuario no encontrado")};
            if (method.equals("GET")) return new Object[]{200, publicView(acc)};
            if (method.equals("PUT")) {
                String p = str(body(ex), "password");
                if (p == null || p.length() < 4) return new Object[]{400, Map.of("error", "password (min. 4 caracteres)")};
                String salt = randomHex(16);
                acc.put("salt", salt);
                acc.put("password_hash", sha256(salt + p));
                acc.put("token", "");
                repo.save(acc);
                return new Object[]{200, Map.of("message", "Contraseña actualizada", "username", u)};
            }
            if (method.equals("DELETE")) {
                repo.delete(u);
                return new Object[]{200, Map.of("message", "Usuario eliminado", "username", u)};
            }
        }
        return new Object[]{404, Map.of("error", "Ruta no encontrada")};
    }

    static Map<String, String> publicView(Map<String, String> acc) {
        Map<String, String> m = new LinkedHashMap<>();
        m.put("username", acc.get("username"));
        m.put("created_at", acc.getOrDefault("created_at", ""));
        if (acc.get("last_login") != null) m.put("last_login", acc.get("last_login"));
        return m;
    }

    static JsonObject body(HttpExchange ex) throws IOException {
        String s = new String(ex.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
        try {
            return s.isBlank() ? new JsonObject() : JsonParser.parseString(s).getAsJsonObject();
        } catch (Exception e) {
            return new JsonObject();
        }
    }

    static String str(JsonObject o, String k) {
        return (o.has(k) && !o.get(k).isJsonNull()) ? o.get(k).getAsString() : null;
    }

    static final String DOCS_HTML = "<!doctype html><html><head><meta charset=\"utf-8\"><title>Auth API - Docs</title>"
            + "<link rel=\"stylesheet\" href=\"https://cdn.jsdelivr.net/npm/swagger-ui-dist@5/swagger-ui.css\"></head>"
            + "<body><div id=\"swagger-ui\"></div>"
            + "<script src=\"https://cdn.jsdelivr.net/npm/swagger-ui-dist@5/swagger-ui-bundle.js\"></script>"
            + "<script>SwaggerUIBundle({url: '/openapi.json', dom_id: '#swagger-ui'});</script></body></html>";

    static void send(HttpExchange ex, int status, Object payload) throws IOException {
        sendRaw(ex, status, "application/json; charset=utf-8", GSON.toJson(payload).getBytes(StandardCharsets.UTF_8));
    }

    static void sendRaw(HttpExchange ex, int status, String type, byte[] bytes) throws IOException {
        ex.getResponseHeaders().set("Content-Type", type);
        ex.sendResponseHeaders(status, bytes.length);
        try (OutputStream os = ex.getResponseBody()) {
            os.write(bytes);
        }
    }

    static String randomHex(int n) {
        byte[] b = new byte[n];
        RANDOM.nextBytes(b);
        return HexFormat.of().formatHex(b);
    }

    static String sha256(String s) throws Exception {
        return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(s.getBytes(StandardCharsets.UTF_8)));
    }
}
