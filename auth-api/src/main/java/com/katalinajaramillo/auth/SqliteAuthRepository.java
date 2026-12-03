package com.katalinajaramillo.auth;

import java.io.File;
import java.sql.*;
import java.util.*;

/** Implementación SQLite (entorno local). */
public class SqliteAuthRepository implements AuthRepository {

    private static final String[] COLS = {"username", "salt", "password_hash", "token", "created_at", "last_login"};
    private final String url;

    public SqliteAuthRepository(String path) throws SQLException {
        File parent = new File(path).getAbsoluteFile().getParentFile();
        if (parent != null) parent.mkdirs();
        this.url = "jdbc:sqlite:" + path;
        try (Connection c = conn(); Statement st = c.createStatement()) {
            st.execute("CREATE TABLE IF NOT EXISTS accounts (username TEXT PRIMARY KEY, salt TEXT NOT NULL, "
                    + "password_hash TEXT NOT NULL, token TEXT, created_at TEXT NOT NULL, last_login TEXT)");
        }
    }

    private Connection conn() throws SQLException {
        return DriverManager.getConnection(url);
    }

    private Map<String, String> row(ResultSet rs) throws SQLException {
        Map<String, String> m = new LinkedHashMap<>();
        for (String col : COLS) {
            String v = rs.getString(col);
            if (v != null) m.put(col, v);
        }
        return m;
    }

    @Override
    public synchronized Map<String, String> find(String username) throws SQLException {
        try (Connection c = conn(); PreparedStatement ps = c.prepareStatement("SELECT * FROM accounts WHERE username = ?")) {
            ps.setString(1, username);
            try (ResultSet rs = ps.executeQuery()) {
                return rs.next() ? row(rs) : null;
            }
        }
    }

    @Override
    public synchronized List<Map<String, String>> list() throws SQLException {
        List<Map<String, String>> out = new ArrayList<>();
        try (Connection c = conn(); Statement st = c.createStatement();
             ResultSet rs = st.executeQuery("SELECT * FROM accounts ORDER BY created_at")) {
            while (rs.next()) out.add(row(rs));
        }
        return out;
    }

    @Override
    public synchronized void save(Map<String, String> a) throws SQLException {
        try (Connection c = conn(); PreparedStatement ps = c.prepareStatement(
                "INSERT OR REPLACE INTO accounts (username, salt, password_hash, token, created_at, last_login) VALUES (?,?,?,?,?,?)")) {
            for (int i = 0; i < COLS.length; i++) ps.setString(i + 1, a.get(COLS[i]));
            ps.executeUpdate();
        }
    }

    @Override
    public synchronized void delete(String username) throws SQLException {
        try (Connection c = conn(); PreparedStatement ps = c.prepareStatement("DELETE FROM accounts WHERE username = ?")) {
            ps.setString(1, username);
            ps.executeUpdate();
        }
    }
}
