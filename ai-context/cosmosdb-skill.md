---
description: >
  Azure Cosmos DB performance optimization and best practices guidelines
  for NoSQL, partitioning, queries, and SDK usage. Use when writing,
  reviewing, or refactoring code that interacts with Azure Cosmos DB.
---

# Azure Cosmos DB Best Practices Skill

## Partition Key Selection
- Choose high-cardinality fields (e.g., tenantId, userId, category)
- Avoid hot partitions — distribute writes evenly across partitions
- Consider hierarchical partition keys for multi-tenant SaaS scenarios
- The partition key should appear in most queries' WHERE clause
- Aim for <20 GB logical partition size

## Query Optimization
- Always filter on partition key first to avoid cross-partition fan-out
- Project only needed fields: `SELECT c.id, c.name` not `SELECT *`
- Use composite indexes for `ORDER BY` on multiple fields
- Use parameterized queries (`@param`) to leverage query plan caching
- Avoid cross-partition queries in hot paths (latency + RU impact)
- Use `OFFSET/LIMIT` with continuation tokens for pagination
- Prefer `EXISTS` over `ARRAY_CONTAINS` for sub-query patterns
- Check `x-ms-request-charge` (SDK: `response.RequestCharge`) on every call

## SDK Best Practices (.NET)
- Use **singleton** `CosmosClient` — one per application lifetime, register in DI
- Enable **Direct** connection mode for production (lower latency, higher throughput)
- Use **Gateway** mode only for emulator and restrictive network environments
- Set `ApplicationRegion` or `ApplicationPreferredRegions` to nearest Azure region
- Use `CosmosClientOptions.AllowBulkExecution = true` for batch imports (>100 items)
- Always pass `PartitionKey` in `ItemRequestOptions` and `QueryRequestOptions`
- Use `ReadItemAsync` for point reads (~1 RU) instead of query when possible
- Use `TransactionalBatch` for multi-document atomic operations within a partition
- Use `ChangeFeedProcessor` for event-driven architectures

## Data Modeling
- Embed related data that is read together (denormalize for read performance)
- Use reference documents for data that changes independently
- Design for your access patterns, not for normalization
- Consider document size limit: 2 MB max per document
- Use `_etag` for optimistic concurrency control
- Set TTL on documents that have a natural expiration

## Cost Optimization
- Use autoscale throughput for variable workloads
- Use serverless for dev/test and sporadic workloads
- Monitor and right-size provisioned RU/s based on actual usage
- Use the Azure Cosmos DB capacity calculator for planning
- Exclude unnecessary paths from indexing to save write RU

## Connection Resilience
- The SDK handles retries for 429 (rate limited) and transient errors automatically
- Configure `CosmosClientOptions.MaxRetryAttemptsOnRateLimitedRequests`
- Configure `CosmosClientOptions.MaxRetryWaitTimeOnRateLimitedRequests`
- Use `CosmosClientOptions.EnableContentResponseOnWrite = false` to save bandwidth
