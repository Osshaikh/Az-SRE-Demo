<#
.SYNOPSIS
    End-to-end deployment script for Azure SRE Agent Demo

.DESCRIPTION
    This script deploys the complete SRE Agent demo infrastructure and applications:
    1. Creates Azure infrastructure (AKS, Log Analytics, ACR)
    2. Builds and pushes application container images
    3. Deploys applications to AKS
    4. Configures monitoring and alerts

.PARAMETER ResourceGroup
    Azure Resource Group name (default: AI)

.PARAMETER Location
    Azure region for deployment (default: eastus)

.PARAMETER BaseName
    Base name for resources (default: bfl-sre)

.PARAMETER SkipInfra
    Skip infrastructure deployment (if already deployed)

.PARAMETER SkipBuild
    Skip container image build (if images already exist)

.EXAMPLE
    .\deploy.ps1 -ResourceGroup "AI" -Location "eastus"
    .\deploy.ps1 -SkipInfra -SkipBuild  # Only deploy apps
#>

param(
    [string]$ResourceGroup = "AI",
    [string]$Location = "eastus",
    [string]$BaseName = "bfl-sre",
    [switch]$SkipInfra,
    [switch]$SkipBuild,
    [switch]$WhatIf
)

$ErrorActionPreference = "Stop"
$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectRoot = Split-Path -Parent $ScriptRoot

# Colors for output
function Write-Success { param($Message) Write-Host "✅ $Message" -ForegroundColor Green }
function Write-Warning { param($Message) Write-Host "⚠️  $Message" -ForegroundColor Yellow }
function Write-Error { param($Message) Write-Host "❌ $Message" -ForegroundColor Red }
function Write-Info { param($Message) Write-Host "ℹ️  $Message" -ForegroundColor Cyan }
function Write-Step { param($Step, $Message) Write-Host "`n[$Step] $Message" -ForegroundColor Yellow }

# Banner
Write-Host @"

╔═══════════════════════════════════════════════════════════════╗
║           Azure SRE Agent Demo - Deployment Script            ║
║                                                               ║
║  Resource Group: $($ResourceGroup.PadRight(42))║
║  Location: $($Location.PadRight(48))║
║  Base Name: $($BaseName.PadRight(47))║
╚═══════════════════════════════════════════════════════════════╝

"@ -ForegroundColor Magenta

# Validate prerequisites
Write-Step "0" "Validating prerequisites..."

$required = @("az", "kubectl", "docker")
foreach ($cmd in $required) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
        Write-Error "$cmd is not installed or not in PATH"
        exit 1
    }
}

# Check Azure login
$account = az account show 2>$null | ConvertFrom-Json
if (-not $account) {
    Write-Error "Not logged into Azure. Please run 'az login' first."
    exit 1
}
Write-Success "Logged into Azure as $($account.user.name)"
Write-Info "Subscription: $($account.name) ($($account.id))"

if ($WhatIf) {
    Write-Warning "WhatIf mode - no changes will be made"
}

# ============================================================================
# Step 1: Deploy Infrastructure
# ============================================================================

if (-not $SkipInfra) {
    Write-Step "1" "Deploying Azure Infrastructure..."
    
    # Ensure resource group exists
    Write-Info "Creating resource group $ResourceGroup if it doesn't exist..."
    if (-not $WhatIf) {
        az group create --name $ResourceGroup --location $Location --output none
    }
    
    # Deploy Bicep template
    Write-Info "Deploying Bicep templates..."
    $infraPath = Join-Path $ProjectRoot "infra"
    $deploymentName = "sre-demo-$(Get-Date -Format 'yyyyMMddHHmm')"
    
    if (-not $WhatIf) {
        $deployment = az deployment group create `
            --resource-group $ResourceGroup `
            --template-file "$infraPath\main.bicep" `
            --name $deploymentName `
            --parameters baseName=$BaseName environment=demo `
            --output json | ConvertFrom-Json
        
        if ($LASTEXITCODE -ne 0) {
            Write-Error "Infrastructure deployment failed"
            exit 1
        }
        
        # Extract outputs
        $aksClusterName = $deployment.properties.outputs.aksClusterName.value
        $acrLoginServer = $deployment.properties.outputs.acrLoginServer.value
        
        Write-Success "Infrastructure deployed successfully"
        Write-Info "AKS Cluster: $aksClusterName"
        Write-Info "ACR: $acrLoginServer"
    }
    else {
        Write-Info "[WhatIf] Would deploy Bicep templates"
        $aksClusterName = "$BaseName-aks"
        $acrLoginServer = "${BaseName}acr.azurecr.io"
    }
}
else {
    Write-Warning "Skipping infrastructure deployment"
    $aksClusterName = "$BaseName-aks"
    $acrLoginServer = "$($BaseName -replace '-','')acr.azurecr.io"
}

# ============================================================================
# Step 2: Configure kubectl
# ============================================================================

Write-Step "2" "Configuring kubectl..."

if (-not $WhatIf) {
    az aks get-credentials --resource-group $ResourceGroup --name $aksClusterName --overwrite-existing
    Write-Success "kubectl configured for $aksClusterName"
}
else {
    Write-Info "[WhatIf] Would configure kubectl"
}

# Create namespace
Write-Info "Creating sre-demo namespace..."
if (-not $WhatIf) {
    kubectl create namespace sre-demo --dry-run=client -o yaml | kubectl apply -f -
}

# ============================================================================
# Step 3: Build and Push Container Images
# ============================================================================

if (-not $SkipBuild) {
    Write-Step "3" "Building and pushing container images..."
    
    # Login to ACR
    Write-Info "Logging into ACR..."
    if (-not $WhatIf) {
        az acr login --name $($acrLoginServer -replace '\.azurecr\.io','')
    }
    
    # Build Order Service
    Write-Info "Building Order Service..."
    $orderServicePath = Join-Path $ProjectRoot "apps\order-service"
    if (-not $WhatIf) {
        docker build -t "$acrLoginServer/order-service:latest" $orderServicePath
        docker push "$acrLoginServer/order-service:latest"
        Write-Success "Order Service image pushed"
    }
    
    # Build Inventory Service
    Write-Info "Building Inventory Service..."
    $inventoryServicePath = Join-Path $ProjectRoot "apps\inventory-service"
    if (-not $WhatIf) {
        docker build -t "$acrLoginServer/inventory-service:latest" $inventoryServicePath
        docker push "$acrLoginServer/inventory-service:latest"
        Write-Success "Inventory Service image pushed"
    }
}
else {
    Write-Warning "Skipping container image build"
}

# ============================================================================
# Step 4: Deploy Applications to AKS
# ============================================================================

Write-Step "4" "Deploying applications to AKS..."

# Update manifests with ACR name
$acrName = $acrLoginServer -replace '\.azurecr\.io',''

# Deploy Order Service
Write-Info "Deploying Order Service..."
$orderK8sPath = Join-Path $ProjectRoot "apps\order-service\k8s\deployment.yaml"
if (-not $WhatIf) {
    $orderManifest = Get-Content $orderK8sPath -Raw
    $orderManifest = $orderManifest -replace '\$\{ACR_NAME\}', $acrName
    $orderManifest | kubectl apply -f -
    Write-Success "Order Service deployed"
}

# Deploy Inventory Service
Write-Info "Deploying Inventory Service..."
$inventoryK8sPath = Join-Path $ProjectRoot "apps\inventory-service\k8s\deployment.yaml"
if (-not $WhatIf) {
    $inventoryManifest = Get-Content $inventoryK8sPath -Raw
    $inventoryManifest = $inventoryManifest -replace '\$\{ACR_NAME\}', $acrName
    $inventoryManifest | kubectl apply -f -
    Write-Success "Inventory Service deployed"
}

# ============================================================================
# Step 5: Wait for Deployments
# ============================================================================

Write-Step "5" "Waiting for deployments to be ready..."

if (-not $WhatIf) {
    kubectl rollout status deployment/order-service -n sre-demo --timeout=300s
    kubectl rollout status deployment/inventory-service -n sre-demo --timeout=300s
    Write-Success "All deployments are ready"
}

# ============================================================================
# Step 6: Verify Deployment
# ============================================================================

Write-Step "6" "Verifying deployment..."

if (-not $WhatIf) {
    Write-Host "`n--- Pods ---" -ForegroundColor Cyan
    kubectl get pods -n sre-demo
    
    Write-Host "`n--- Services ---" -ForegroundColor Cyan
    kubectl get svc -n sre-demo
    
    Write-Host "`n--- HPAs ---" -ForegroundColor Cyan
    kubectl get hpa -n sre-demo
}

# ============================================================================
# Summary
# ============================================================================

Write-Host @"

╔═══════════════════════════════════════════════════════════════╗
║                    Deployment Complete! 🎉                     ║
╠═══════════════════════════════════════════════════════════════╣
║                                                               ║
║  AKS Cluster: $($aksClusterName.PadRight(46))║
║  ACR: $($acrLoginServer.PadRight(54))║
║  Resource Group: $($ResourceGroup.PadRight(43))║
║                                                               ║
║  Next Steps:                                                  ║
║  1. Set up port forwarding:                                   ║
║     kubectl port-forward -n sre-demo svc/order-service 3000   ║
║                                                               ║
║  2. Test the services:                                        ║
║     curl http://localhost:3000/health                         ║
║                                                               ║
║  3. Run failure scenarios:                                    ║
║     .\scenarios\app-failure.ps1 -Scenario memory-leak         ║
║     .\scenarios\cluster-failure.ps1 -Scenario node-pressure   ║
║                                                               ║
║  4. Monitor SRE Agent alerts in Azure Portal                  ║
║     Resource Group: AI                                        ║
║                                                               ║
╚═══════════════════════════════════════════════════════════════╝
"@ -ForegroundColor Green
