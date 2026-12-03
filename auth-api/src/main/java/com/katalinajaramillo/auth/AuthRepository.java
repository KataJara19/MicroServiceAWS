package com.katalinajaramillo.auth;

import java.util.List;
import java.util.Map;

/** Capa de datos de Auth API. Implementaciones: SQLite (local) y DynamoDB (AWS). */
public interface AuthRepository {
    Map<String, String> find(String username) throws Exception;

    List<Map<String, String>> list() throws Exception;

    void save(Map<String, String> account) throws Exception;

    void delete(String username) throws Exception;
}
