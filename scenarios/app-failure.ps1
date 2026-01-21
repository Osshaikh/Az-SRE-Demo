<#
.SYNOPSIS
    Application-level failure injection scenarios for SRE Agent Demo

.DESCRIPTION
    This script triggers application-level chaos scenarios to demonstrate
    the Azure SRE Agent's ability to detect, diagnose, and remediate issues.

.PARAMETER Scenario
    The failure scenario to trigger:
    - memory-leak: Gradual memory consumption in Order Service
    - cpu-spike: CPU-intensive operations in both services
    - timeout: Dependency timeout between services
    - crash-loop: Force application crash to create crash loop
    - error-rate: Inject random 500 errors
    - reset: Reset all chaos conditions

.PARAMETER ServiceUrl
    Base URL for the services (default: uses kubectl port-forward)

.EXAMPLE
    .\app-failure.ps1 -Scenario memory-leak
    .\app-failure.ps1 -Scenario reset
#>

param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('memory-leak', 'cpu-spike', 'timeout', 'crash-loop', 'error-rate', 'reset', 'status')]
    [string]$Scenario,
    
    [string]$OrderServiceUrl = "http://localhost:3000",
    [string]$InventoryServiceUrl = "http://localhost:8080",
    
    [switch]$SetupPortForward
)

$ErrorActionPreference = "Stop"

# Colors for output
function Write-Success { param($Message) Write-Host "✅ $Message" -ForegroundColor Green }
function Write-Warning { param($Message) Write-Host "⚠️  $Message" -ForegroundColor Yellow }
function Write-Error { param($Message) Write-Host "❌ $Message" -ForegroundColor Red }
function Write-Info { param($Message) Write-Host "ℹ️  $Message" -ForegroundColor Cyan }

# Banner
Write-Host @"
╔═══════════════════════════════════════════════════════════════╗
║           Azure SRE Agent Demo - App Failure Injection        ║
║                    Scenario: $($Scenario.PadRight(27))             ║
╚═══════════════════════════════════════════════════════════════╝
"@ -ForegroundColor Magenta

# Setup port forwarding if requested
if ($SetupPortForward) {
    Write-Info "Setting up port forwarding to services..."
    
    # Kill any existing port-forwards
    Get-Process -Name "kubectl" -ErrorAction SilentlyContinue | Stop-Process -Force
    
    # Start port forwarding in background
    Start-Process -NoNewWindow kubectl -ArgumentList "port-forward", "-n", "sre-demo", "svc/order-service", "3000:3000"
    Start-Process -NoNewWindow kubectl -ArgumentList "port-forward", "-n", "sre-demo", "svc/inventory-service", "8080:8080"
    
    Start-Sleep -Seconds 3
    Write-Success "Port forwarding established"
}

function Invoke-ChaosEndpoint {
    param(
        [string]$Url,
        [string]$Method = "POST",
        [hashtable]$Body
    )
    
    try {
        $params = @{
            Uri = $Url
            Method = $Method
            ContentType = "application/json"
        }
        
        if ($Body) {
            $params.Body = ($Body | ConvertTo-Json)
        }
        
        $response = Invoke-RestMethod @params
        return $response
    }
    catch {
        Write-Error "Failed to call $Url : $_"
        return $null
    }
}

# Execute scenario
switch ($Scenario) {
    "memory-leak" {
        Write-Warning "TRIGGERING MEMORY LEAK SCENARIO"
        Write-Info "This will cause gradual memory consumption in Order Service"
        Write-Info "Expected SRE Agent Response: Detect high memory → Analyze → Recommend pod restart"
        
        $result = Invoke-ChaosEndpoint -Url "$OrderServiceUrl/chaos/memory-leak"
        Write-Success "Memory leak activated in Order Service"
        Write-Host ($result | ConvertTo-Json) -ForegroundColor Gray
        
        Write-Info @"

MONITORING TIPS:
- Watch memory grow: kubectl top pods -n sre-demo -w
- Check health endpoint: curl $OrderServiceUrl/health
- View Azure Monitor alerts in portal
- SRE Agent should detect this within 3-5 minutes
"@
    }
    
    "cpu-spike" {
        Write-Warning "TRIGGERING CPU SPIKE SCENARIO"
        Write-Info "This will cause high CPU usage on every request"
        Write-Info "Expected SRE Agent Response: Detect high CPU → Analyze workload → Recommend HPA/scaling"
        
        $result1 = Invoke-ChaosEndpoint -Url "$OrderServiceUrl/chaos/cpu-spike"
        Write-Success "CPU spike activated in Order Service"
        
        $result2 = Invoke-ChaosEndpoint -Url "$InventoryServiceUrl/chaos/cpu-spike"
        Write-Success "CPU spike activated in Inventory Service"
        
        Write-Info @"

MONITORING TIPS:
- Watch CPU usage: kubectl top pods -n sre-demo -w
- Generate load: for i in {1..100}; do curl -X POST $OrderServiceUrl/orders -H 'Content-Type: application/json' -d '{"customerId":"test","items":[{"productId":"PROD-001","quantity":1}]}' & done
- SRE Agent should detect this within 3-5 minutes
"@
    }
    
    "timeout" {
        Write-Warning "TRIGGERING TIMEOUT SCENARIO"
        Write-Info "Order Service calls to Inventory Service will timeout"
        Write-Info "Expected SRE Agent Response: Detect timeouts → Trace dependencies → Suggest circuit breaker"
        
        $result = Invoke-ChaosEndpoint -Url "$OrderServiceUrl/chaos/timeout"
        Write-Success "Timeout chaos activated in Order Service"
        
        # Also add slow response to inventory
        $result2 = Invoke-ChaosEndpoint -Url "$InventoryServiceUrl/chaos/slow-response" -Body @{ delay = 35 }
        Write-Success "Slow response (35s) activated in Inventory Service"
        
        Write-Info @"

MONITORING TIPS:
- Create orders to trigger timeouts: curl -X POST $OrderServiceUrl/orders -H 'Content-Type: application/json' -d '{"customerId":"test","items":[{"productId":"PROD-001","quantity":1}]}'
- Check application logs for timeout errors
- SRE Agent should correlate errors between services
"@
    }
    
    "crash-loop" {
        Write-Warning "TRIGGERING CRASH LOOP SCENARIO"
        Write-Info "This will crash the Order Service pod multiple times"
        Write-Info "Expected SRE Agent Response: Detect CrashLoopBackOff → Analyze logs → Identify root cause"
        
        # Crash the service multiple times
        for ($i = 1; $i -le 3; $i++) {
            Write-Info "Crash attempt $i of 3..."
            try {
                $result = Invoke-ChaosEndpoint -Url "$OrderServiceUrl/chaos/crash"
                Write-Success "Crash triggered"
            }
            catch {
                Write-Warning "Service crashed (expected)"
            }
            Start-Sleep -Seconds 15  # Wait for pod to restart
        }
        
        Write-Info @"

MONITORING TIPS:
- Watch pod restarts: kubectl get pods -n sre-demo -w
- Check crash loop status: kubectl describe pod -n sre-demo -l app=order-service
- SRE Agent should detect CrashLoopBackOff within 2-3 minutes
"@
    }
    
    "error-rate" {
        Write-Warning "TRIGGERING ERROR RATE SCENARIO"
        Write-Info "50% of requests will return 500 errors"
        Write-Info "Expected SRE Agent Response: Detect error spike → Analyze patterns → Investigate"
        
        $result = Invoke-ChaosEndpoint -Url "$InventoryServiceUrl/chaos/error-rate" -Body @{ rate = 0.5 }
        Write-Success "Error injection activated in Inventory Service (50% rate)"
        
        Write-Info @"

MONITORING TIPS:
- Generate traffic to see errors: for i in {1..50}; do curl $InventoryServiceUrl/inventory; done
- Check Container Insights for error rate
- SRE Agent should detect elevated error rate
"@
    }
    
    "reset" {
        Write-Info "RESETTING ALL CHAOS CONDITIONS"
        
        $result1 = Invoke-ChaosEndpoint -Url "$OrderServiceUrl/chaos/reset"
        Write-Success "Order Service chaos reset"
        
        $result2 = Invoke-ChaosEndpoint -Url "$InventoryServiceUrl/chaos/reset"
        Write-Success "Inventory Service chaos reset"
        
        Write-Success "All chaos conditions have been deactivated"
    }
    
    "status" {
        Write-Info "CHECKING CHAOS STATUS"
        
        Write-Host "`n--- Order Service ---" -ForegroundColor Cyan
        $status1 = Invoke-ChaosEndpoint -Url "$OrderServiceUrl/chaos/status" -Method "GET"
        Write-Host ($status1 | ConvertTo-Json -Depth 5) -ForegroundColor Gray
        
        Write-Host "`n--- Inventory Service ---" -ForegroundColor Cyan
        $status2 = Invoke-ChaosEndpoint -Url "$InventoryServiceUrl/chaos/status" -Method "GET"
        Write-Host ($status2 | ConvertTo-Json -Depth 5) -ForegroundColor Gray
    }
}

Write-Host @"

╔═══════════════════════════════════════════════════════════════╗
║  Monitor the SRE Agent (bfl-sre) in Azure Portal for alerts!  ║
║  Resource Group: AI                                            ║
╚═══════════════════════════════════════════════════════════════╝
"@ -ForegroundColor Magenta
