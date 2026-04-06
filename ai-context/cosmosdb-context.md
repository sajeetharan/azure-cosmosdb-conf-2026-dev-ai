# Azure Cosmos DB Project Context
#
# This file provides AI coding assistants with schema and convention
# information about the Azure Cosmos DB containers in this project.
# Place in your project root or reference from copilot-instructions.md.

## Database: ecommerce-db
- **API**: NoSQL (SQL API)
- **Consistency Level**: Session (default)
- **Regions**: East US (primary), West US 2 (secondary)
- **SDK**: Microsoft.Azure.Cosmos v3 (.NET)

---

## Container: products
- **Partition Key**: `/category`
- **Throughput**: Autoscale 400–4000 RU/s
- **TTL**: Disabled

### Schema
```json
{
  "id": "string (UUID)",
  "category": "string — e.g., 'electronics', 'books', 'clothing'",
  "name": "string",
  "description": "string",
  "price": "number (decimal)",
  "inventory": "integer",
  "tags": ["string"],
  "vendor": {
    "id": "string",
    "name": "string"
  },
  "images": ["string (URL)"],
  "ratings": {
    "average": "number",
    "count": "integer"
  },
  "createdAt": "string (ISO 8601)",
  "updatedAt": "string (ISO 8601)"
}
```

### Indexing Policy
```json
{
  "indexingMode": "consistent",
  "automatic": true,
  "includedPaths": [{ "path": "/*" }],
  "excludedPaths": [
    { "path": "/description/?" },
    { "path": "/images/?" }
  ],
  "compositeIndexes": [
    [
      { "path": "/category", "order": "ascending" },
      { "path": "/price", "order": "descending" }
    ],
    [
      { "path": "/category", "order": "ascending" },
      { "path": "/ratings/average", "order": "descending" }
    ]
  ]
}
```

### Common Queries
1. Products by category sorted by price: `SELECT * FROM c WHERE c.category = @cat ORDER BY c.price DESC`
2. Top-rated products in category: `SELECT TOP 10 * FROM c WHERE c.category = @cat ORDER BY c.ratings.average DESC`
3. Search by tags: `SELECT * FROM c WHERE ARRAY_CONTAINS(c.tags, @tag)`
4. Low-inventory alert: `SELECT c.id, c.name, c.inventory FROM c WHERE c.inventory < 10`

---

## Container: orders
- **Partition Key**: `/customerId`
- **Throughput**: Autoscale 400–4000 RU/s
- **TTL**: 7,776,000 seconds (90 days) on completed orders
- **Change Feed**: Enabled, consumed by `order-processor` Azure Function

### Schema
```json
{
  "id": "string (UUID)",
  "customerId": "string (UUID)",
  "orderNumber": "string (ORD-YYYYMMDD-XXXX)",
  "items": [
    {
      "productId": "string",
      "name": "string",
      "quantity": "integer",
      "unitPrice": "number"
    }
  ],
  "subtotal": "number",
  "tax": "number",
  "total": "number",
  "status": "string — enum: Pending | Processing | Shipped | Delivered | Cancelled",
  "shippingAddress": {
    "street": "string",
    "city": "string",
    "state": "string",
    "zip": "string",
    "country": "string"
  },
  "createdAt": "string (ISO 8601)",
  "updatedAt": "string (ISO 8601)",
  "ttl": "integer (seconds, set on completed orders)"
}
```

### Indexing Policy
```json
{
  "indexingMode": "consistent",
  "automatic": true,
  "includedPaths": [{ "path": "/*" }],
  "excludedPaths": [
    { "path": "/shippingAddress/?" },
    { "path": "/items/?" }
  ],
  "compositeIndexes": [
    [
      { "path": "/customerId", "order": "ascending" },
      { "path": "/createdAt", "order": "descending" }
    ],
    [
      { "path": "/status", "order": "ascending" },
      { "path": "/createdAt", "order": "descending" }
    ]
  ]
}
```

### Common Queries
1. Recent orders for customer: `SELECT * FROM c WHERE c.customerId = @cid ORDER BY c.createdAt DESC`
2. Orders by status: `SELECT * FROM c WHERE c.customerId = @cid AND c.status = @status`
3. Order total for period: `SELECT VALUE SUM(c.total) FROM c WHERE c.customerId = @cid AND c.createdAt >= @start`

---

## Container: customers
- **Partition Key**: `/id`
- **Throughput**: Autoscale 400–1000 RU/s

### Schema
```json
{
  "id": "string (UUID)",
  "email": "string",
  "name": {
    "first": "string",
    "last": "string"
  },
  "tier": "string — enum: Free | Silver | Gold | Platinum",
  "createdAt": "string (ISO 8601)"
}
```

---

## Conventions & Best Practices
- All IDs are UUIDs generated client-side (`Guid.NewGuid()`)
- **Always** include partition key in WHERE clauses
- **Always** use parameterized queries (never string concatenation)
- Prefer point reads (`ReadItemAsync`) over queries when id + partition key are known
- Project only needed fields — avoid `SELECT *` in production
- Target: <1 RU for point reads, <10 RU for single-partition queries
- Use `TransactionalBatch` for multi-document atomicity within a partition
- Log `RequestCharge` from every response for RU monitoring
- Use singleton `CosmosClient` pattern (one per app lifetime)
- Use `ConnectionMode.Direct` in production, `ConnectionMode.Gateway` for emulator
- Handle HTTP 429 (TooManyRequests) — the SDK retries automatically, but monitor it
