<#
.SYNOPSIS
    Seeds the Azure Cosmos DB Emulator with demo data.
.DESCRIPTION
    Creates the ecommerce-db database with products and orders containers,
    then inserts sample documents matching the schema in ai-context/cosmosdb-context.md.
    Uses the Cosmos DB REST API directly - no SDK installation required.
#>

param(
    [string]$Endpoint = "https://127.0.0.1:8081",
    [string]$Key = "C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw==",
    [switch]$Force
)

$ErrorActionPreference = "Stop"

# ============================================================
# Cosmos DB REST API helpers
# ============================================================

function Get-CosmosAuthHeader {
    param(
        [string]$Verb,
        [string]$ResourceType,
        [string]$ResourceLink,
        [string]$Date,
        [string]$MasterKey
    )

    $keyBytes = [System.Convert]::FromBase64String($MasterKey)
    $hmac = [System.Security.Cryptography.HMACSHA256]::new($keyBytes)

    $payload = "$($Verb.ToLower())`n$($ResourceType.ToLower())`n$($ResourceLink.ToLower())`n$($Date.ToLower())`n`n"
    $hashBytes = $hmac.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($payload))
    $signature = [System.Convert]::ToBase64String($hashBytes)

    $hmac.Dispose()

    return [System.Web.HttpUtility]::UrlEncode("type=master&ver=1.0&sig=$signature")
}

function Invoke-CosmosRequest {
    param(
        [string]$Verb,
        [string]$Url,
        [string]$ResourceType,
        [string]$ResourceLink,
        [object]$Body,
        [string]$PartitionKey
    )

    $date = [DateTime]::UtcNow.ToString("R")
    $auth = Get-CosmosAuthHeader -Verb $Verb -ResourceType $ResourceType `
        -ResourceLink $ResourceLink -Date $date -MasterKey $Key

    $headers = @{
        "Authorization"       = $auth
        "x-ms-date"           = $date
        "x-ms-version"        = "2018-12-31"
    }

    if ($PartitionKey) {
        $headers["x-ms-documentdb-partitionkey"] = "[$([char]34)$PartitionKey$([char]34)]"
    }

    $params = @{
        Method      = $Verb
        Uri         = $Url
        Headers     = $headers
        ContentType = "application/json"
    }

    # Skip certificate validation for emulator's self-signed cert
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        $params["SkipCertificateCheck"] = $true
    }

    if ($Body) {
        $jsonBody = $Body | ConvertTo-Json -Depth 10 -Compress
        $params["Body"] = $jsonBody
    }

    try {
        return Invoke-RestMethod @params
    }
    catch {
        $response = $_.Exception.Response
        if ($response) {
            $status = [int]$response.StatusCode
            if ($status -eq 409) {
                return $null  # Already exists - not an error
            }
            # Read error body for diagnostics
            try {
                $stream = $response.GetResponseStream()
                $reader = [System.IO.StreamReader]::new($stream)
                $errorBody = $reader.ReadToEnd()
                $reader.Dispose()
                Write-Host "  ERROR ($status): $errorBody" -ForegroundColor Red
            } catch {}
        }
        throw
    }
}

# For PowerShell 5.1: bypass self-signed cert validation
if ($PSVersionTable.PSVersion.Major -lt 7) {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12

    if (-not ([System.Management.Automation.PSTypeName]'TrustAllCerts').Type) {
        Add-Type @"
using System.Net;
using System.Net.Security;
using System.Security.Cryptography.X509Certificates;
public class TrustAllCerts {
    public static void Enable() {
        ServicePointManager.ServerCertificateValidationCallback =
            delegate { return true; };
    }
}
"@
    }
    [TrustAllCerts]::Enable()
}

Add-Type -AssemblyName System.Web

# ============================================================
# Create database (with retry for emulator warm-up)
# ============================================================

Write-Host "  Creating database 'ecommerce-db'..." -ForegroundColor Gray
$dbCreated = $false
$maxRetries = 15
for ($attempt = 1; $attempt -le $maxRetries; $attempt++) {
    try {
        Invoke-CosmosRequest -Verb "POST" `
            -Url "$Endpoint/dbs" `
            -ResourceType "dbs" `
            -ResourceLink "" `
            -Body @{ id = "ecommerce-db" } | Out-Null
        $dbCreated = $true
        break
    }
    catch {
        if ($attempt -lt $maxRetries) {
            Write-Host "  Emulator not ready yet, retrying in 3s... (attempt $attempt/$maxRetries)" -ForegroundColor Gray
            Start-Sleep -Seconds 3
        } else {
            throw
        }
    }
}
if (-not $dbCreated) {
    throw "Failed to create database after $maxRetries attempts."
}

# ============================================================
# Create containers
# ============================================================

Write-Host "  Creating container 'products' (PK: /category)..." -ForegroundColor Gray
Invoke-CosmosRequest -Verb "POST" `
    -Url "$Endpoint/dbs/ecommerce-db/colls" `
    -ResourceType "colls" `
    -ResourceLink "dbs/ecommerce-db" `
    -Body @{
        id = "products"
        partitionKey = @{
            paths = @("/category")
            kind  = "Hash"
            version = 2
        }
    } | Out-Null

Write-Host "  Creating container 'orders' (PK: /customerId)..." -ForegroundColor Gray
Invoke-CosmosRequest -Verb "POST" `
    -Url "$Endpoint/dbs/ecommerce-db/colls" `
    -ResourceType "colls" `
    -ResourceLink "dbs/ecommerce-db" `
    -Body @{
        id = "orders"
        partitionKey = @{
            paths = @("/customerId")
            kind  = "Hash"
            version = 2
        }
    } | Out-Null

# ============================================================
# Seed products (200+)
# ============================================================

# Product name templates per category
$productTemplates = @{
    electronics = @(
        @{ prefix = "Wireless Noise-Cancelling Headphones";  tags = @("audio", "wireless", "noise-cancelling"); priceMin = 79; priceMax = 349 },
        @{ prefix = "4K Ultra HD Monitor";                   tags = @("monitor", "4k", "usb-c", "hdr"); priceMin = 299; priceMax = 899 },
        @{ prefix = "Mechanical Gaming Keyboard";            tags = @("keyboard", "gaming", "mechanical", "rgb"); priceMin = 59; priceMax = 199 },
        @{ prefix = "USB-C Hub";                             tags = @("hub", "usb-c", "peripherals"); priceMin = 29; priceMax = 79 },
        @{ prefix = "Portable SSD";                          tags = @("storage", "ssd", "portable"); priceMin = 89; priceMax = 249 },
        @{ prefix = "Bluetooth Speaker";                     tags = @("audio", "bluetooth", "portable"); priceMin = 39; priceMax = 199 },
        @{ prefix = "Wireless Mouse";                        tags = @("mouse", "wireless", "ergonomic"); priceMin = 25; priceMax = 99 },
        @{ prefix = "Webcam HD";                             tags = @("webcam", "streaming", "video"); priceMin = 49; priceMax = 179 },
        @{ prefix = "Laptop Stand";                          tags = @("stand", "ergonomic", "aluminum"); priceMin = 29; priceMax = 89 },
        @{ prefix = "Wireless Charger";                      tags = @("charger", "wireless", "qi"); priceMin = 19; priceMax = 59 },
        @{ prefix = "Smart Watch";                           tags = @("wearable", "fitness", "smart"); priceMin = 149; priceMax = 499 },
        @{ prefix = "Noise Cancelling Earbuds";              tags = @("audio", "earbuds", "anc"); priceMin = 79; priceMax = 299 },
        @{ prefix = "External GPU Dock";                     tags = @("gpu", "thunderbolt", "gaming"); priceMin = 299; priceMax = 799 },
        @{ prefix = "Digital Drawing Tablet";                tags = @("tablet", "drawing", "creative"); priceMin = 59; priceMax = 399 },
        @{ prefix = "USB Microphone";                        tags = @("microphone", "usb", "streaming"); priceMin = 49; priceMax = 199 }
    )
    books = @(
        @{ prefix = "C# in Depth";                           tags = @("programming", "csharp", "dotnet"); priceMin = 29; priceMax = 59 },
        @{ prefix = "Designing Data-Intensive Applications"; tags = @("architecture", "distributed-systems", "databases"); priceMin = 34; priceMax = 54 },
        @{ prefix = "Azure Cosmos DB Definitive Guide";      tags = @("cosmosdb", "azure", "nosql"); priceMin = 39; priceMax = 59 },
        @{ prefix = "Clean Architecture";                    tags = @("architecture", "patterns", "design"); priceMin = 29; priceMax = 49 },
        @{ prefix = "Domain-Driven Design";                  tags = @("ddd", "patterns", "modeling"); priceMin = 39; priceMax = 64 },
        @{ prefix = "Kubernetes in Action";                  tags = @("kubernetes", "containers", "devops"); priceMin = 34; priceMax = 59 },
        @{ prefix = "Machine Learning Engineering";          tags = @("ml", "ai", "engineering"); priceMin = 39; priceMax = 64 },
        @{ prefix = "Fundamentals of Software Architecture"; tags = @("architecture", "fundamentals", "patterns"); priceMin = 34; priceMax = 54 },
        @{ prefix = "The Pragmatic Programmer";              tags = @("programming", "best-practices", "career"); priceMin = 29; priceMax = 49 },
        @{ prefix = "Distributed Systems";                   tags = @("distributed", "networking", "systems"); priceMin = 39; priceMax = 69 }
    )
    clothing = @(
        @{ prefix = "Developer Hoodie";       tags = @("hoodie", "developer", "azure"); priceMin = 49; priceMax = 89 },
        @{ prefix = "Tech Conference T-Shirt"; tags = @("tshirt", "conference", "pack"); priceMin = 19; priceMax = 49 },
        @{ prefix = "Coding Beanie";           tags = @("beanie", "winter", "developer"); priceMin = 15; priceMax = 35 },
        @{ prefix = "Cloud Architect Cap";     tags = @("cap", "hat", "cloud"); priceMin = 19; priceMax = 39 },
        @{ prefix = "DevOps Polo Shirt";       tags = @("polo", "devops", "professional"); priceMin = 34; priceMax = 59 },
        @{ prefix = "Hackathon Jacket";        tags = @("jacket", "hackathon", "team"); priceMin = 69; priceMax = 129 },
        @{ prefix = "Programmer Socks Pack";   tags = @("socks", "fun", "pack"); priceMin = 12; priceMax = 29 },
        @{ prefix = "API Designer Scarf";      tags = @("scarf", "winter", "design"); priceMin = 24; priceMax = 49 }
    )
    home = @(
        @{ prefix = "Smart LED Desk Lamp";        tags = @("lamp", "smart-home", "led"); priceMin = 49; priceMax = 129 },
        @{ prefix = "Ergonomic Office Chair";      tags = @("chair", "ergonomic", "office"); priceMin = 299; priceMax = 799 },
        @{ prefix = "Standing Desk Converter";     tags = @("desk", "standing", "ergonomic"); priceMin = 149; priceMax = 399 },
        @{ prefix = "Cable Management Kit";        tags = @("cables", "organization", "desk"); priceMin = 19; priceMax = 49 },
        @{ prefix = "Whiteboard Wall Panel";       tags = @("whiteboard", "brainstorming", "office"); priceMin = 39; priceMax = 99 },
        @{ prefix = "Monitor Light Bar";           tags = @("light", "monitor", "eye-care"); priceMin = 29; priceMax = 69 },
        @{ prefix = "Desk Mat XXL";                tags = @("deskmat", "mouse-pad", "workspace"); priceMin = 19; priceMax = 49 },
        @{ prefix = "Smart Power Strip";           tags = @("power", "smart-home", "usb"); priceMin = 24; priceMax = 59 },
        @{ prefix = "Acoustic Foam Panel Set";     tags = @("acoustic", "sound", "home-office"); priceMin = 29; priceMax = 79 },
        @{ prefix = "Air Purifier for Home Office"; tags = @("air", "purifier", "health"); priceMin = 79; priceMax = 249 }
    )
    sports = @(
        @{ prefix = "Fitness Tracker Band";    tags = @("fitness", "tracker", "wearable"); priceMin = 29; priceMax = 99 },
        @{ prefix = "Yoga Mat Premium";        tags = @("yoga", "mat", "exercise"); priceMin = 24; priceMax = 69 },
        @{ prefix = "Adjustable Dumbbell Set"; tags = @("weights", "dumbbell", "strength"); priceMin = 99; priceMax = 349 },
        @{ prefix = "Resistance Band Kit";     tags = @("resistance", "bands", "training"); priceMin = 19; priceMax = 49 },
        @{ prefix = "Running Shoes";           tags = @("shoes", "running", "athletic"); priceMin = 79; priceMax = 179 },
        @{ prefix = "Jump Rope Digital";       tags = @("cardio", "jump-rope", "digital"); priceMin = 19; priceMax = 39 },
        @{ prefix = "Water Bottle Smart";      tags = @("bottle", "hydration", "smart"); priceMin = 24; priceMax = 49 },
        @{ prefix = "Foam Roller";             tags = @("recovery", "foam-roller", "massage"); priceMin = 19; priceMax = 49 }
    )
    kitchen = @(
        @{ prefix = "Smart Coffee Maker";      tags = @("coffee", "smart", "appliance"); priceMin = 79; priceMax = 249 },
        @{ prefix = "Precision Kitchen Scale";  tags = @("scale", "precision", "baking"); priceMin = 19; priceMax = 49 },
        @{ prefix = "Electric Kettle";          tags = @("kettle", "tea", "temperature"); priceMin = 29; priceMax = 89 },
        @{ prefix = "Blender Pro";              tags = @("blender", "smoothie", "kitchen"); priceMin = 49; priceMax = 199 },
        @{ prefix = "Air Fryer";                tags = @("fryer", "healthy", "cooking"); priceMin = 69; priceMax = 179 },
        @{ prefix = "Sous Vide Cooker";         tags = @("sous-vide", "precision", "cooking"); priceMin = 79; priceMax = 199 },
        @{ prefix = "Instant Pot Multi-Cooker"; tags = @("instant-pot", "multi-cooker", "pressure"); priceMin = 59; priceMax = 149 },
        @{ prefix = "Chef Knife Set";           tags = @("knives", "chef", "stainless"); priceMin = 49; priceMax = 199 }
    )
}

$vendors = @(
    @{ id = "vendor-01"; name = "AudioTech" },
    @{ id = "vendor-02"; name = "DisplayPro" },
    @{ id = "vendor-03"; name = "KeyCraft" },
    @{ id = "vendor-04"; name = "StoragePlus" },
    @{ id = "vendor-05"; name = "TechBooks Publishing" },
    @{ id = "vendor-06"; name = "DevWear" },
    @{ id = "vendor-07"; name = "SmartHome Co" },
    @{ id = "vendor-08"; name = "FitGear" },
    @{ id = "vendor-09"; name = "KitchenSmart" },
    @{ id = "vendor-10"; name = "GadgetWorld" }
)

$variants = @("Pro", "Lite", "Plus", "Max", "Mini", "Ultra", "SE", "Gen 2", "Gen 3", "v2", "XL", "Compact", "Premium", "Elite", "Studio")

$rng = [System.Random]::new(42)  # Fixed seed for reproducible data
$categories = @("electronics", "books", "clothing", "home", "sports", "kitchen")
$products = [System.Collections.ArrayList]::new()

$prodIndex = 1
foreach ($cat in $categories) {
    $templates = $productTemplates[$cat]
    # Generate ~34 products per category (6 categories x 34 = 204)
    $count = if ($cat -eq "electronics") { 50 } elseif ($cat -eq "books") { 40 } else { 28 }
    for ($i = 0; $i -lt $count; $i++) {
        $tmpl = $templates[$i % $templates.Count]
        $variant = $variants[$rng.Next($variants.Count)]
        $name = if ($i -lt $templates.Count) { $tmpl.prefix } else { "$($tmpl.prefix) $variant" }

        $price = [math]::Round($tmpl.priceMin + ($rng.NextDouble() * ($tmpl.priceMax - $tmpl.priceMin)), 2)
        $inventory = $rng.Next(0, 300)
        $ratingAvg = [math]::Round(3.0 + ($rng.NextDouble() * 2.0), 1)
        $ratingCount = $rng.Next(5, 800)
        $vendor = $vendors[$rng.Next($vendors.Count)]

        $baseDate = [DateTime]::new(2025, 6, 1).AddDays($rng.Next(0, 300))
        $updateDate = $baseDate.AddDays($rng.Next(1, 90))

        $product = @{
            id          = "prod-$($prodIndex.ToString('D3'))"
            category    = $cat
            name        = $name
            description = "High-quality $name for modern $cat enthusiasts."
            price       = $price
            inventory   = $inventory
            tags        = $tmpl.tags
            vendor      = $vendor
            images      = @("https://example.com/images/$cat-$($prodIndex).jpg")
            ratings     = @{ average = $ratingAvg; count = $ratingCount }
            createdAt   = $baseDate.ToString("yyyy-MM-ddTHH:mm:ssZ")
            updatedAt   = $updateDate.ToString("yyyy-MM-ddTHH:mm:ssZ")
        }
        [void]$products.Add($product)
        $prodIndex++
    }
}

Write-Host "  Inserting $($products.Count) products..." -ForegroundColor Gray
$productCount = 0
foreach ($product in $products) {
    Invoke-CosmosRequest -Verb "POST" `
        -Url "$Endpoint/dbs/ecommerce-db/colls/products/docs" `
        -ResourceType "docs" `
        -ResourceLink "dbs/ecommerce-db/colls/products" `
        -Body $product `
        -PartitionKey $product.category | Out-Null
    $productCount++
    if ($productCount % 50 -eq 0) {
        Write-Host "    ... $productCount products inserted" -ForegroundColor Gray
    }
}
Write-Host "  Inserted $productCount products." -ForegroundColor Green

# ============================================================
# Seed orders (200+)
# ============================================================

$customerIds = @("cust-42", "cust-77", "cust-123", "cust-55", "cust-88", "cust-14",
                 "cust-201", "cust-302", "cust-99", "cust-150", "cust-67", "cust-245",
                 "cust-33", "cust-178", "cust-410", "cust-512", "cust-8", "cust-91",
                 "cust-275", "cust-360")

$statuses = @("Pending", "Processing", "Shipped", "Delivered", "Cancelled")
$statusWeights = @(0.15, 0.10, 0.15, 0.50, 0.10)  # Delivered is most common

$addresses = @(
    @{ street = "123 Main St";       city = "Seattle";       state = "WA"; zip = "98101"; country = "US" },
    @{ street = "456 Oak Ave";       city = "Portland";      state = "OR"; zip = "97201"; country = "US" },
    @{ street = "789 Pine Rd";       city = "San Francisco"; state = "CA"; zip = "94102"; country = "US" },
    @{ street = "321 Elm Blvd";      city = "Austin";        state = "TX"; zip = "73301"; country = "US" },
    @{ street = "555 Cedar Ln";      city = "Denver";        state = "CO"; zip = "80201"; country = "US" },
    @{ street = "100 Maple Dr";      city = "Chicago";       state = "IL"; zip = "60601"; country = "US" },
    @{ street = "200 Birch Way";     city = "New York";      state = "NY"; zip = "10001"; country = "US" },
    @{ street = "350 Walnut St";     city = "Boston";        state = "MA"; zip = "02101"; country = "US" },
    @{ street = "42 Spruce Ct";      city = "Miami";         state = "FL"; zip = "33101"; country = "US" },
    @{ street = "88 Redwood Pl";     city = "Atlanta";       state = "GA"; zip = "30301"; country = "US" }
)

function Get-WeightedStatus {
    param([System.Random]$Rng)
    $roll = $Rng.NextDouble()
    $cumulative = 0.0
    for ($i = 0; $i -lt $statuses.Count; $i++) {
        $cumulative += $statusWeights[$i]
        if ($roll -le $cumulative) { return $statuses[$i] }
    }
    return $statuses[$statuses.Count - 1]
}

$orders = [System.Collections.ArrayList]::new()
$orderRng = [System.Random]::new(123)  # Fixed seed for reproducible data

for ($i = 1; $i -le 200; $i++) {
    $custId = $customerIds[$orderRng.Next($customerIds.Count)]
    $custIndex = [array]::IndexOf($customerIds, $custId)
    $address = $addresses[$custIndex % $addresses.Count]

    $orderDate = [DateTime]::new(2025, 7, 1).AddDays($orderRng.Next(0, 270))
    $updateDate = $orderDate.AddDays($orderRng.Next(0, 14))
    $orderNum = "ORD-$($orderDate.ToString('yyyyMMdd'))-$($i.ToString('D4'))"

    $status = Get-WeightedStatus -Rng $orderRng

    # Pick 1-4 random products as line items
    $itemCount = $orderRng.Next(1, 5)
    $items = @()
    $subtotal = 0.0
    for ($j = 0; $j -lt $itemCount; $j++) {
        $prod = $products[$orderRng.Next($products.Count)]
        $qty = $orderRng.Next(1, 4)
        $items += @{
            productId = $prod.id
            name      = $prod.name
            quantity  = $qty
            unitPrice = $prod.price
        }
        $subtotal += $prod.price * $qty
    }
    $subtotal = [math]::Round($subtotal, 2)
    $tax = [math]::Round($subtotal * 0.08, 2)
    $total = [math]::Round($subtotal + $tax, 2)

    $order = @{
        id              = "order-$($i.ToString('D3'))"
        customerId      = $custId
        orderNumber     = $orderNum
        items           = $items
        subtotal        = $subtotal
        tax             = $tax
        total           = $total
        status          = $status
        shippingAddress = $address
        createdAt       = $orderDate.ToString("yyyy-MM-ddTHH:mm:ssZ")
        updatedAt       = $updateDate.ToString("yyyy-MM-ddTHH:mm:ssZ")
    }
    [void]$orders.Add($order)
}

Write-Host "  Inserting $($orders.Count) orders..." -ForegroundColor Gray
$orderCount = 0
foreach ($order in $orders) {
    Invoke-CosmosRequest -Verb "POST" `
        -Url "$Endpoint/dbs/ecommerce-db/colls/orders/docs" `
        -ResourceType "docs" `
        -ResourceLink "dbs/ecommerce-db/colls/orders" `
        -Body $order `
        -PartitionKey $order.customerId | Out-Null
    $orderCount++
    if ($orderCount % 50 -eq 0) {
        Write-Host "    ... $orderCount orders inserted" -ForegroundColor Gray
    }
}
Write-Host "  Inserted $orderCount orders." -ForegroundColor Green
