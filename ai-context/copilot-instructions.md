# GitHub Copilot Instructions for Azure Cosmos DB Project
#
# This file is automatically loaded by GitHub Copilot for every
# chat interaction and code completion in this workspace.
# Place at: .github/copilot-instructions.md

## Project Overview
This is a .NET 9 e-commerce application using Azure Cosmos DB NoSQL API
as the primary data store. The solution follows clean architecture with
repository pattern for data access.

## Azure Cosmos DB Configuration
- **Database**: ecommerce-db
- **API**: NoSQL (formerly SQL API)
- **SDK**: Microsoft.Azure.Cosmos v3 (latest stable)
- **Connection Mode**: Direct (production), Gateway (emulator/testing)
- **Serialization**: System.Text.Json with camelCase property naming

## Containers & Partition Keys
| Container  | Partition Key   | Purpose              |
|------------|-----------------|----------------------|
| products   | /category       | Product catalog      |
| orders     | /customerId     | Order management     |
| customers  | /id             | Customer profiles    |

## Code Generation Rules

### Queries
- Always include partition key in WHERE clauses
- Use parameterized queries with `QueryDefinition.WithParameter()`
- Never use string concatenation/interpolation in queries
- Project only needed fields (no SELECT * in production code)
- Use `OFFSET/LIMIT` with continuation tokens for pagination, not `OFFSET` alone for large result sets

### SDK Usage
- Use singleton `CosmosClient` injected via DI
- Always use `async/await` with `ConfigureAwait(false)` in library code
- Prefer `ReadItemAsync` (point read) over queries when id + partition key are known
- Use `TransactionalBatch` for atomic multi-item operations within same partition
- Set `PartitionKey` in `QueryRequestOptions` for all queries
- Check and log `response.RequestCharge` on every operation

### Error Handling
- The SDK automatically retries HTTP 429 (rate limiting)
- Handle `CosmosException` — check `.StatusCode` for specific errors
- Use `.StatusCode == HttpStatusCode.NotFound` for missing items
- Never catch and swallow exceptions silently

### Data Models
- Use C# records or classes with `System.Text.Json` attributes
- Property names in C# should be PascalCase; JSON serialization handles camelCase
- All IDs are string UUIDs generated with `Guid.NewGuid().ToString()`
- Use `JsonPropertyName` attribute only when the property name differs from camelCase convention

### Testing
- Use `ConnectionMode.Gateway` when connecting to the emulator
- The emulator connection string uses a well-known key (do not treat as secret)
- Create isolated databases per test class, clean up in `DisposeAsync`
- Validate RU costs in tests with assertions on `RequestCharge`

### Naming Conventions
- Repository classes: `{Entity}Repository` (e.g., `ProductRepository`)
- Interface: `I{Entity}Repository`
- DTOs: `{Entity}Dto`
- Container constants in a static class: `CosmosContainers.Products`, etc.
