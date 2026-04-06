<#
.SYNOPSIS
    Sets up the Azure Cosmos DB Emulator for local development.
.DESCRIPTION
    Starts the Docker-based emulator, waits for it to be healthy,
    exports and trusts the emulator certificate, and opens Data Explorer.
#>

param(
    [switch]$Reset,
    [switch]$SkipCertificateImport,
    [switch]$SkipOpenBrowser,
    [switch]$SkipSeedData,
    [int]$TimeoutSeconds = 120
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

function Assert-CommandExists {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Required command '$Name' was not found in PATH."
    }
}

function Test-HttpsUrl {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Url
    )

    $null = curl.exe -k -s -o NUL $Url
    return $LASTEXITCODE -eq 0
}

function Get-ContainerHealthStatus {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ContainerName
    )

    $status = & docker inspect $ContainerName --format "{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}" 2>$null
    if ($LASTEXITCODE -ne 0) {
        return $null
    }

    return ($status | Select-Object -First 1).Trim()
}

function Export-ServerCertificate {
    param(
        [Parameter(Mandatory = $true)]
        [string]$HostName,

        [Parameter(Mandatory = $true)]
        [int]$Port,

        [Parameter(Mandatory = $true)]
        [string]$OutputPath
    )

    try {
        $tcpClient = [System.Net.Sockets.TcpClient]::new($HostName, $Port)
        try {
            $sslStream = [System.Net.Security.SslStream]::new(
                $tcpClient.GetStream(),
                $false,
                { param($sender, $certificate, $chain, $errors) return $true }
            )

            try {
                $sslStream.AuthenticateAsClient($HostName)
                $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($sslStream.RemoteCertificate)
                [System.IO.File]::WriteAllBytes($OutputPath, $certificate.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
                return
            }
            finally {
                $sslStream.Dispose()
            }
        }
        finally {
            $tcpClient.Dispose()
        }
    }
    catch {
        Write-Host "  TLS certificate export failed from host; copying certificate from Docker container instead." -ForegroundColor Yellow
        $null = & docker cp "cosmos-vnext:/home/cosmosdev/cosmosdevroot.crt" $OutputPath
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $OutputPath)) {
            throw
        }
    }
}

function Import-CertificateIfMissing {
    param(
        [Parameter(Mandatory = $true)]
        [string]$CertPath
    )

    $certificate = Get-PfxCertificate -FilePath $CertPath
    $existingCertificate = Get-ChildItem -Path "Cert:\CurrentUser\Root" | Where-Object { $_.Thumbprint -eq $certificate.Thumbprint }

    if ($existingCertificate) {
        Write-Host "  Certificate already trusted in CurrentUser Root store." -ForegroundColor Green
        return
    }

    Import-Certificate -FilePath $CertPath -CertStoreLocation "Cert:\CurrentUser\Root" | Out-Null
    Write-Host "  Certificate imported into CurrentUser Root store." -ForegroundColor Green
}

Assert-CommandExists -Name "docker"
Assert-CommandExists -Name "curl.exe"

$cosmosEndpoint = "https://127.0.0.1:8081/"
$explorerUrl = "https://127.0.0.1:1234/"
$emulatorKey = "C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw=="

Push-Location $PSScriptRoot
try {
    if ($Reset) {
        Write-Host "[0/5] Resetting existing emulator container..." -ForegroundColor Yellow
        docker compose down --remove-orphans
    }

Write-Host "========================================" -ForegroundColor Cyan
Write-Host " Azure Cosmos DB Emulator Setup" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

# Step 1: Start the emulator
Write-Host "`n[1/5] Starting Cosmos DB emulator..." -ForegroundColor Yellow
docker compose up -d --force-recreate --remove-orphans

# Step 2: Wait for emulator to be healthy
Write-Host "[2/5] Waiting for emulator to be ready..." -ForegroundColor Yellow
$elapsed = 0
$ready = $false
while ($elapsed -lt $TimeoutSeconds) {
    $healthStatus = Get-ContainerHealthStatus -ContainerName "cosmos-vnext"
    if ($healthStatus -eq "healthy") {
        $ready = $true
        break
    }
    Start-Sleep -Seconds 3
    $elapsed += 3
    if ($healthStatus) {
        Write-Host "  Waiting... ($elapsed/$TimeoutSeconds seconds, health=$healthStatus)" -ForegroundColor Gray
    } else {
        Write-Host "  Waiting... ($elapsed/$TimeoutSeconds seconds)" -ForegroundColor Gray
    }
}

if (-not $ready) {
    Write-Host "ERROR: Emulator did not start within $TimeoutSeconds seconds." -ForegroundColor Red
    exit 1
}
Write-Host "  Emulator is ready!" -ForegroundColor Green

if ((-not (Test-HttpsUrl -Url $cosmosEndpoint)) -or (-not (Test-HttpsUrl -Url $explorerUrl))) {
    Write-Host "  WARNING: Host HTTPS probe failed, but Docker reports the emulator is healthy. Continuing with certificate export and seeding." -ForegroundColor Yellow
}

# Step 3: Export and trust the certificate
Write-Host "[3/5] Exporting emulator certificate..." -ForegroundColor Yellow
$certPath = Join-Path $PSScriptRoot "cosmos-emulator.cer"
Export-ServerCertificate -HostName "127.0.0.1" -Port 8081 -OutputPath $certPath
Write-Host "  Certificate saved to: $certPath" -ForegroundColor Green

if ($SkipCertificateImport) {
    Write-Host "  Skipping certificate import." -ForegroundColor Gray
    Write-Host "  To trust manually on Windows: Import-Certificate -FilePath '$certPath' -CertStoreLocation 'Cert:\CurrentUser\Root'" -ForegroundColor Gray
} else {
    Write-Host "  Importing certificate into CurrentUser Root store..." -ForegroundColor Yellow
    Import-CertificateIfMissing -CertPath $certPath
}

# Step 4: Seed demo data
Write-Host "[4/5] Seeding demo data..." -ForegroundColor Yellow
if ($SkipSeedData) {
    Write-Host "  Skipping data seeding." -ForegroundColor Gray
} else {
    $seedScript = Join-Path $PSScriptRoot "Seed-Data.ps1"
    if (Test-Path $seedScript) {
        & $seedScript -Endpoint $cosmosEndpoint.TrimEnd('/') -Key $emulatorKey
        Write-Host "  Demo data seeded successfully." -ForegroundColor Green
    } else {
        Write-Host "  WARNING: Seed-Data.ps1 not found at $seedScript - skipping." -ForegroundColor Yellow
    }
}

# Step 5: Open Data Explorer
Write-Host "[5/5] Opening Data Explorer..." -ForegroundColor Yellow
if ($SkipOpenBrowser) {
    Write-Host "  Skipping browser launch." -ForegroundColor Gray
} else {
    Start-Process $explorerUrl | Out-Null
    Write-Host "  Opened $explorerUrl" -ForegroundColor Green
}

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host " Setup Complete!" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Endpoint:      https://127.0.0.1:8081" -ForegroundColor White
Write-Host "  Data Explorer: https://127.0.0.1:1234/" -ForegroundColor White
Write-Host '  Key:           C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+...' -ForegroundColor White
Write-Host ""
}
finally {
    Pop-Location
}

