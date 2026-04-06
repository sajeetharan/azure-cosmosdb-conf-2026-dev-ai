# Azure Cosmos DB Demo

Hands-on demo workspace for running the Azure Cosmos DB Linux Emulator locally, seeding sample e-commerce data, and executing integration tests.

## What This Demo Includes

- Local Cosmos DB emulator startup with Docker
- Automatic certificate export and trust (Windows CurrentUser root store)
- Demo data seeding for:
  - Database: `ecommerce-db`
  - Container: `products` (partition key: `/category`)
  - Container: `orders` (partition key: `/customerId`)
- .NET integration tests for CRUD, query, transactional batch, and RU-focused checks

## Prerequisites

- Windows PowerShell 5.1+
- Docker Desktop (running)
- .NET SDK 9.0+

## Quick Start

From this folder (`presentation/demo`):

```powershell
./Start-Demo.ps1
```

This command:

1. Starts the emulator container
2. Waits for readiness
3. Exports and trusts the emulator certificate
4. Seeds demo data
5. Opens Data Explorer

## Useful Startup Options

```powershell
# Recreate emulator container first
./Start-Demo.ps1 -Reset

# Skip trusting cert in Windows cert store
./Start-Demo.ps1 -SkipCertificateImport

# Skip launching browser
./Start-Demo.ps1 -SkipOpenBrowser

# Skip seeding data
./Start-Demo.ps1 -SkipSeedData

# Increase startup timeout
./Start-Demo.ps1 -TimeoutSeconds 180
```

## Endpoints

- Cosmos endpoint: `https://127.0.0.1:8081`
- Data Explorer: `https://127.0.0.1:1234/`

## Run Integration Tests

```powershell
cd testing
dotnet test CosmosDB.Demo.IntegrationTests.csproj --filter Category=Integration
```

## Folder Guide

- `ai-context/`: Copilot context files (schema, prompts, assistant instructions)
- `emulator/`: Docker compose and setup/seeding scripts
- `prompting/`: Sample prompt patterns for demo scenarios
- `testing/`: Cosmos integration tests and pipeline sample
- `vscode-config/`: VS Code workspace suggestions/settings

## Notes

- The emulator uses a self-signed certificate. This demo script handles cert trust on Windows.
- If localhost TLS has issues on your machine, this demo is configured around `127.0.0.1`.
- If Docker is not running, startup will fail early.
