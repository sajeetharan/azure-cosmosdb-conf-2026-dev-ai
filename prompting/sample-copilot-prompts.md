### @workspace query to get the top 10 orders by total for customer "cust-123" from the orders container, using the composite index, projecting only id, orderNumber, total, status, and createdAt

### @workspace create a repository for the products container that implements CRUD operations with pagination, RU logging, and optimistic concurrency using etags

### @workspace generate the C# data model for the orders container based on the schema in cosmosdb-context.md

### @workspace suggest an indexing policy for a new "reviews" container where users query by productId + rating, and sort by createdAt descending

### @workspace write an integration test that verifies our ProductRepository.GetByCategoryAsync method returns paginated results with correct continuation tokens against the Cosmos DB emulator

### @workspace how should I handle the change feed from the orders container to update a materialized view in a "customer-order-summary" container?

### @workspace review my query for RU efficiency — SELECT * FROM c WHERE c.status = 'Pending' — and suggest improvements based on our indexing policy
