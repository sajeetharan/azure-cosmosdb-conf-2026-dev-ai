param(
    [switch]$Reset,
    [switch]$SkipCertificateImport,
    [switch]$SkipOpenBrowser,
    [switch]$SkipSeedData,
    [int]$TimeoutSeconds = 120
)

$scriptPath = Join-Path $PSScriptRoot "emulator\Setup-Emulator.ps1"

& $scriptPath `
    -Reset:$Reset `
    -SkipCertificateImport:$SkipCertificateImport `
    -SkipOpenBrowser:$SkipOpenBrowser `
    -SkipSeedData:$SkipSeedData `
    -TimeoutSeconds $TimeoutSeconds
