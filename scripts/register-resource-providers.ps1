[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [guid]$SubscriptionId
)

$ErrorActionPreference = 'Stop'

if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw 'Azure CLI is required. Install it and sign in before running this script.'
}

$subscription = $SubscriptionId.ToString()
$accountId = az account show --subscription $subscription --query id --output tsv --only-show-errors
if ($LASTEXITCODE -ne 0 -or $accountId -ne $subscription) {
    throw "Unable to access subscription $subscription. Sign in to the correct tenant and check your access."
}

$namespaces = @(
    'Microsoft.ApiManagement'
    'Microsoft.App'
    'Microsoft.CognitiveServices'
    'Microsoft.ContainerRegistry'
    'Microsoft.Insights'
    'Microsoft.ManagedIdentity'
    'Microsoft.Network'
    'Microsoft.OperationalInsights'
    'Microsoft.Storage'
)

$failed = @()
foreach ($namespace in $namespaces) {
    $state = az provider show --namespace $namespace --subscription $subscription --query registrationState --output tsv --only-show-errors
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($state)) {
        Write-Warning "Could not read the registration state of $namespace."
        $failed += $namespace
        continue
    }

    if ($state -eq 'Registered' -or $state -eq 'Registering') {
        Write-Host "${namespace}: $state"
        continue
    }

    if ($PSCmdlet.ShouldProcess("$namespace in subscription $subscription", 'Register resource provider')) {
        az provider register --namespace $namespace --subscription $subscription --output none --only-show-errors
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Failed to request registration of $namespace."
            $failed += $namespace
            continue
        }

        $state = az provider show --namespace $namespace --subscription $subscription --query registrationState --output tsv --only-show-errors
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($state)) {
            Write-Warning "Registration was requested, but the state of $namespace could not be read."
            $failed += $namespace
            continue
        }
        Write-Host "${namespace}: $state"
        if ($state -ne 'Registered' -and $state -ne 'Registering') {
            Write-Warning "Registration of $namespace is not complete or in progress."
            $failed += $namespace
        }
    }
}

if ($failed.Count -gt 0) {
    throw "Resource provider registration failed or could not be verified: $($failed -join ', ')."
}