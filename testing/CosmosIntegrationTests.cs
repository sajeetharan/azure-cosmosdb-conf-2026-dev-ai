// ============================================================
// Integration Tests for Azure Cosmos DB using the Emulator
// ============================================================
// These tests demonstrate:
//   - Emulator-based integration testing
//   - Test isolation with per-test containers
//   - Async lifecycle management (IAsyncLifetime)
//   - Practical query and CRUD testing patterns
// ============================================================

using Microsoft.Azure.Cosmos;
using System.Net;
using System.Net.Http;
using Xunit;

namespace CosmosDB.Demo.Tests;

/// <summary>
/// Base class that manages emulator connection and database lifecycle.
/// Creates a unique database per test class, cleans up after all tests.
/// </summary>
public abstract class CosmosIntegrationTestBase : IAsyncLifetime
{
    private static readonly string EmulatorEndpoint =
        Environment.GetEnvironmentVariable("COSMOS_ENDPOINT") ?? "https://localhost:8081";

    private static readonly string EmulatorKey =
        Environment.GetEnvironmentVariable("COSMOS_KEY")
        ?? "C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw==";

    protected CosmosClient Client { get; private set; } = null!;
    protected Database Database { get; private set; } = null!;

    private readonly string _databaseId = $"test-{Guid.NewGuid():N}";

    public async Task InitializeAsync()
    {
        Client = new CosmosClient(EmulatorEndpoint, EmulatorKey, new CosmosClientOptions
        {
            ConnectionMode = ConnectionMode.Gateway, // Gateway mode for emulator
            HttpClientFactory = () => CreateEmulatorHttpClient(),
            SerializerOptions = new CosmosSerializationOptions
            {
                PropertyNamingPolicy = CosmosPropertyNamingPolicy.CamelCase
            }
        });

        Database = await Client.CreateDatabaseIfNotExistsAsync(_databaseId);
        await InitializeContainersAsync();
    }

    private static HttpClient CreateEmulatorHttpClient()
    {
        var handler = new HttpClientHandler();
        handler.ServerCertificateCustomValidationCallback = (message, _, _, _) =>
            message.RequestUri?.Host is "localhost" or "127.0.0.1";

        return new HttpClient(handler, disposeHandler: true);
    }

    protected virtual Task InitializeContainersAsync()
    {
        return Task.CompletedTask;
    }

    public async Task DisposeAsync()
    {
        try
        {
            await Database.DeleteAsync();
        }
        catch
        {
            // Best-effort cleanup
        }
        Client?.Dispose();
    }
}

// ============================================================
// Product Catalog Integration Tests
// ============================================================
[Trait("Category", "Integration")]
public class ProductCatalogTests : CosmosIntegrationTestBase
{
    private Container _container = null!;

    protected override async Task InitializeContainersAsync()
    {
        _container = (await Database.CreateContainerIfNotExistsAsync(
            "products", "/category", 400)).Container;
    }

    [Fact]
    public async Task CreateProduct_ShouldReturnCreatedItem()
    {
        // Arrange
        var product = new
        {
            id = Guid.NewGuid().ToString(),
            category = "electronics",
            name = "Wireless Keyboard",
            price = 49.99,
            tags = new[] { "peripherals", "wireless" }
        };

        // Act
        var response = await _container.CreateItemAsync(product,
            new PartitionKey(product.category));

        // Assert
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        Assert.True(response.RequestCharge < 20,
            $"RU cost too high: {response.RequestCharge}");
    }

    [Fact]
    public async Task PointRead_WithPartitionKey_ShouldBeLowRU()
    {
        // Arrange
        var id = Guid.NewGuid().ToString();
        await _container.CreateItemAsync(new
        {
            id,
            category = "electronics",
            name = "USB-C Hub",
            price = 29.99
        }, new PartitionKey("electronics"));

        // Act
        var response = await _container.ReadItemAsync<dynamic>(
            id, new PartitionKey("electronics"));

        // Assert
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.True(response.RequestCharge <= 1,
            $"Point read should be ~1 RU but was {response.RequestCharge}");
    }

    [Fact]
    public async Task QueryByCategory_ShouldReturnFilteredResults()
    {
        // Arrange - seed multiple categories
        await _container.CreateItemAsync(new
        {
            id = Guid.NewGuid().ToString(), category = "electronics",
            name = "Laptop", price = 999.99
        }, new PartitionKey("electronics"));

        await _container.CreateItemAsync(new
        {
            id = Guid.NewGuid().ToString(), category = "books",
            name = "C# in Depth", price = 39.99
        }, new PartitionKey("books"));

        await _container.CreateItemAsync(new
        {
            id = Guid.NewGuid().ToString(), category = "electronics",
            name = "Monitor", price = 349.99
        }, new PartitionKey("electronics"));

        // Act
        var query = new QueryDefinition(
            "SELECT c.id, c.name, c.price FROM c WHERE c.category = @category")
            .WithParameter("@category", "electronics");

        var iterator = _container.GetItemQueryIterator<dynamic>(query,
            requestOptions: new QueryRequestOptions
            {
                PartitionKey = new PartitionKey("electronics"),
                MaxItemCount = 10
            });

        var results = new List<dynamic>();
        double totalRU = 0;

        while (iterator.HasMoreResults)
        {
            var response = await iterator.ReadNextAsync();
            results.AddRange(response);
            totalRU += response.RequestCharge;
        }

        // Assert
        Assert.Equal(2, results.Count);
        Assert.True(totalRU < 10,
            $"Query should be < 10 RU but was {totalRU}");
    }

    [Fact]
    public async Task UpsertProduct_ShouldUpdateExisting()
    {
        // Arrange
        var id = Guid.NewGuid().ToString();
        await _container.CreateItemAsync(new
        {
            id,
            category = "electronics",
            name = "Old Name",
            price = 19.99
        }, new PartitionKey("electronics"));

        // Act
        var response = await _container.UpsertItemAsync(new
        {
            id,
            category = "electronics",
            name = "Updated Name",
            price = 24.99
        }, new PartitionKey("electronics"));

        // Assert
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);

        var readBack = await _container.ReadItemAsync<dynamic>(
            id, new PartitionKey("electronics"));
        Assert.Equal("Updated Name", (string)readBack.Resource.name);
    }
}

// ============================================================
// Order Processing Integration Tests
// ============================================================
[Trait("Category", "Integration")]
public class OrderProcessingTests : CosmosIntegrationTestBase
{
    private Container _container = null!;

    protected override async Task InitializeContainersAsync()
    {
        _container = (await Database.CreateContainerIfNotExistsAsync(
            new ContainerProperties
            {
                Id = "orders",
                PartitionKeyPath = "/customerId",
                DefaultTimeToLive = -1, // Enable TTL but don't auto-expire
                IndexingPolicy = new IndexingPolicy
                {
                    CompositeIndexes =
                    {
                        new System.Collections.ObjectModel.Collection<CompositePath>
                        {
                            new() { Path = "/customerId", Order = CompositePathSortOrder.Ascending },
                            new() { Path = "/createdAt", Order = CompositePathSortOrder.Descending }
                        }
                    }
                }
            },
            400)).Container;
    }

    [Fact]
    public async Task CreateOrder_WithTransactionalBatch_ShouldBeAtomic()
    {
        // Arrange
        var customerId = Guid.NewGuid().ToString();
        var orderId = Guid.NewGuid().ToString();

        var order = new
        {
            id = orderId,
            customerId,
            items = new[]
            {
                new { productId = "p1", name = "Laptop", quantity = 1, unitPrice = 999.99 }
            },
            total = 999.99,
            status = "Pending",
            createdAt = DateTime.UtcNow
        };

        var orderEvent = new
        {
            id = Guid.NewGuid().ToString(),
            customerId,
            type = "OrderCreated",
            orderId,
            timestamp = DateTime.UtcNow
        };

        // Act - both operations in a single transactional batch
        var batch = _container.CreateTransactionalBatch(new PartitionKey(customerId))
            .CreateItem(order)
            .CreateItem(orderEvent);

        var batchResponse = await batch.ExecuteAsync();

        // Assert
        Assert.True(batchResponse.IsSuccessStatusCode);
        Assert.Equal(2, batchResponse.Count);
    }

    [Fact]
    public async Task GetRecentOrders_ShouldReturnTopFiveMostRecentOrders()
    {
        // Arrange - seed 15 orders
        var customerId = Guid.NewGuid().ToString();
        for (int i = 0; i < 15; i++)
        {
            await _container.CreateItemAsync(new
            {
                id = Guid.NewGuid().ToString(),
                customerId,
                total = 10.00 * (i + 1),
                status = "Delivered",
                createdAt = DateTime.UtcNow.AddDays(-i)
            }, new PartitionKey(customerId));
        }

        // Act - get the five most recent orders
        var query = new QueryDefinition(
            "SELECT TOP 5 c.id, c.total, c.createdAt FROM c WHERE c.customerId = @cid ORDER BY c.createdAt DESC")
            .WithParameter("@cid", customerId);

        var iterator = _container.GetItemQueryIterator<dynamic>(query,
            requestOptions: new QueryRequestOptions
            {
                PartitionKey = new PartitionKey(customerId),
                MaxItemCount = 5
            });

        var firstPage = await iterator.ReadNextAsync();

        // Assert
        Assert.Equal(5, firstPage.Count);
    }
}
