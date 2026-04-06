# Effective Prompting for Azure Cosmos DB with AI Assistants
#
# This file contains real-world prompt examples you can use
# with GitHub Copilot, Copilot Chat, or other AI assistants
# to generate high-quality Azure Cosmos DB code.
#
# Each section shows: BAD prompt → GOOD prompt → WHY it's better

# ================================================================
# 1. GENERATING QUERIES
# ================================================================

## ❌ Bad: Vague query request
"""
Write a query to get orders
"""
# Result: SELECT * FROM c — no partition key, no filtering, high RU cost

## ✅ Good: Specific query with constraints
"""
Write an Azure Cosmos DB NoSQL query for the "orders" container.
- Partition key: /customerId
- Return fields: id, orderNumber, total, status, createdAt
- Filter: orders for a specific customer (parameterized) with status 'Pending' or 'Processing'
- Order by: createdAt descending
- Use the composite index on (customerId ASC, createdAt DESC)
- Limit: 20 results
"""
# Expected output:
# SELECT c.id, c.orderNumber, c.total, c.status, c.createdAt
# FROM c
# WHERE c.customerId = @customerId
#   AND c.status IN ('Pending', 'Processing')
# ORDER BY c.createdAt DESC
# OFFSET 0 LIMIT 20


# ================================================================
# 2. GENERATING SDK CODE
# ================================================================

## ❌ Bad: No context about SDK or patterns
"""
Create a class to read data from Cosmos DB
"""

## ✅ Good: Full context with conventions
"""
Create a C# repository class called ProductRepository that:
- Uses Microsoft.Azure.Cosmos SDK v3
- Takes CosmosClient via constructor injection (singleton)
- Database: "ecommerce-db", Container: "products", Partition key: /category
- Methods:
  1. GetByIdAsync(string id, string category) — point read, return Product or null
  2. GetByCategoryAsync(string category, int pageSize, string? continuationToken)
     — paginated query, return (List<Product>, string? nextToken)
  3. CreateAsync(Product product) — create item, return Product with RU logged
  4. UpdateAsync(Product product) — replace item with etag check for concurrency
- Use System.Text.Json serialization (camelCase)
- Log RequestCharge from every response using ILogger
- Use async/await with ConfigureAwait(false)
"""


# ================================================================
# 3. GENERATING DATA MODELS
# ================================================================

## ❌ Bad: Missing schema details
"""
Create a model for a product in Cosmos DB
"""

## ✅ Good: Complete schema specification
"""
Create a C# record for an Azure Cosmos DB document in the "products" container:
- id: string (UUID, partition key is NOT id)
- category: string (this IS the partition key)
- name: string (required)
- description: string (optional)
- price: decimal
- inventory: int
- tags: List<string>
- vendor: nested object with id (string) and name (string)
- ratings: nested object with average (double) and count (int)
- createdAt: DateTime (ISO 8601)
- updatedAt: DateTime (ISO 8601)
- _etag: string (for optimistic concurrency, read-only)

Use System.Text.Json attributes. Make it a C# record with init properties.
Include a static method to create a new product with generated id and timestamps.
"""


# ================================================================
# 4. GENERATING INDEXING POLICIES
# ================================================================

## ❌ Bad: No access pattern info
"""
What indexing should I use for my Cosmos DB container?
"""

## ✅ Good: Access patterns drive indexing
"""
Suggest an Azure Cosmos DB indexing policy for my "products" container.

Access patterns:
1. Filter by category + sort by price (most frequent, ~60% of queries)
2. Filter by category + sort by ratings.average (recommendation page)
3. Filter by tags using ARRAY_CONTAINS (search feature)
4. Point reads by id + category (product detail page)

Fields I never query on: description, images (large text/array fields)

Generate the JSON indexing policy with:
- Appropriate composite indexes for the sort patterns
- Excluded paths for large unqueried fields
- Include a brief RU impact comment for each index decision
"""


# ================================================================
# 5. GENERATING TESTS
# ================================================================

## ❌ Bad: No test specifics
"""
Write tests for my Cosmos DB code
"""

## ✅ Good: Specific test scenarios
"""
Write xUnit integration tests for the ProductRepository class that runs
against the Azure Cosmos DB emulator (https://localhost:8081).

Test scenarios:
1. CreateAsync — creates product, verify HTTP 201, assert RU < 15
2. GetByIdAsync — point read, verify returns correct product, assert RU ≤ 1
3. GetByIdAsync with wrong partition key — should return null
4. GetByCategoryAsync — seed 20 products in 'electronics', request page of 5,
   verify pagination returns correct page size and continuation token
5. UpdateAsync — create product, update name, verify etag changes

Use IAsyncLifetime to create/delete a test database per test class.
Use ConnectionMode.Gateway for the emulator.
"""


# ================================================================
# 6. ARCHITECTURE DECISIONS
# ================================================================

## ✅ Good: Ask AI to evaluate Cosmos DB design choices
"""
I'm designing an e-commerce app on Azure Cosmos DB NoSQL.
I have 3 access patterns:
  1. Get product by ID (1000 reads/sec)
  2. List products by category, sorted by price (200 queries/sec)
  3. Get all orders for a customer, sorted by date (500 queries/sec)

Should I:
A) Put products and orders in the same container with a "type" discriminator
B) Use separate containers for products and orders
C) Use hierarchical partition keys

Consider: RU cost, query simplicity, operational overhead, and future
scalability to multi-tenant. My budget is 10,000 RU/s autoscale.
"""


# ================================================================
# 7. PROMPTING TIPS SUMMARY
# ================================================================
#
# 1. ALWAYS specify: container name, partition key, SDK version
# 2. ALWAYS list the fields/schema you're working with
# 3. ALWAYS mention your indexes (composite, range)
# 4. ALWAYS set RU budget targets ("< 10 RU per query")
# 5. ALWAYS specify language, framework, serialization
# 6. USE context files so you don't repeat yourself
# 7. PASTE actual Data Explorer output for model generation
# 8. ASK AI to explain RU costs, not just write queries
# 9. VALIDATE AI output: check RequestCharge in your tests
# 10. ITERATE: "make this query more efficient" with RU data
