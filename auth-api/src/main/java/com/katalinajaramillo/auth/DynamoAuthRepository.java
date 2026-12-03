package com.katalinajaramillo.auth;

import software.amazon.awssdk.http.urlconnection.UrlConnectionHttpClient;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.dynamodb.DynamoDbClient;
import software.amazon.awssdk.services.dynamodb.DynamoDbClientBuilder;
import software.amazon.awssdk.services.dynamodb.model.*;

import java.net.URI;
import java.util.*;

/** Implementación DynamoDB (entorno AWS). Clave de partición: username (S). */
public class DynamoAuthRepository implements AuthRepository {

    private final DynamoDbClient client;
    private final String table;

    public DynamoAuthRepository(String table, String region, String endpoint) {
        DynamoDbClientBuilder b = DynamoDbClient.builder()
                .region(Region.of(region))
                .httpClient(UrlConnectionHttpClient.create());
        if (endpoint != null && !endpoint.isBlank()) b.endpointOverride(URI.create(endpoint));
        this.client = b.build();
        this.table = table;
    }

    private static Map<String, String> toMap(Map<String, AttributeValue> item) {
        Map<String, String> m = new LinkedHashMap<>();
        item.forEach((k, v) -> { if (v.s() != null) m.put(k, v.s()); });
        return m;
    }

    @Override
    public Map<String, String> find(String username) {
        GetItemResponse r = client.getItem(GetItemRequest.builder().tableName(table)
                .key(Map.of("username", AttributeValue.fromS(username))).build());
        return r.hasItem() && !r.item().isEmpty() ? toMap(r.item()) : null;
    }

    @Override
    public List<Map<String, String>> list() {
        List<Map<String, String>> out = new ArrayList<>();
        client.scanPaginator(ScanRequest.builder().tableName(table).build())
                .items().forEach(i -> out.add(toMap(i)));
        return out;
    }

    @Override
    public void save(Map<String, String> account) {
        Map<String, AttributeValue> item = new HashMap<>();
        account.forEach((k, v) -> { if (v != null && !v.isEmpty()) item.put(k, AttributeValue.fromS(v)); });
        client.putItem(PutItemRequest.builder().tableName(table).item(item).build());
    }

    @Override
    public void delete(String username) {
        client.deleteItem(DeleteItemRequest.builder().tableName(table)
                .key(Map.of("username", AttributeValue.fromS(username))).build());
    }
}
