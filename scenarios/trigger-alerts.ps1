<#
.SYNOPSIS
    Trigger alert scenarios for Azure SRE Agent Demo

.DESCRIPTION
    This script triggers various failure scenarios that will be detected by
    Azure Monitor alerts and picked up by the Azure SRE Agent (bfl-sre).

.PARAMETER Scenario
    The failure scenario to trigger:
    - oom: Trigger OOM (Out of Memory) by crashing container
    - app-errors: Generate application errors in logs  
    - pod-crash: Force pod to crash and restart multiple times
    - all: Run all scenarios sequentially
    - reset: Reset all chaos conditions

.EXAMPLE
    .\trigger-alerts.ps1 -Scenario oom
    .\trigger-alerts.ps1 -Scenario app-errors
    .\trigger-alerts.ps1 -Scenario all
#>

param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('oom', 'app-errors', 'pod-crash', 'memory-leak', 'cpu-spike', 'all', 'reset', 'status')]
    [string]$Scenario
)

$ErrorActionPreference = "Continue"
$IngressIP = "172.193.21.4"
$OrderServiceUrl = "http://$IngressIP/order"
$InventoryServiceUrl = "http://$IngressIP/inventory"

# Colors for output
function Write-Success { param($Message) Write-Host "✅ $Message" -ForegroundColor Green }
function Write-Warn { param($Message) Write-Host "⚠️  $Message" -ForegroundColor Yellow }
function Write-Err { param($Message) Write-Host "❌ $Message" -ForegroundColor Red }
function Write-Info { param($Message) Write-Host "ℹ️  $Message" -ForegroundColor Cyan }

# Banner
Write-Host @"

╔═══════════════════════════════════════════════════════════════════╗
║        Azure SRE Agent Demo - Alert Trigger Simulation            ║
║                    Scenario: $($Scenario.ToUpper().PadRight(30))       ║
╚═══════════════════════════════════════════════════════════════════╝

"@ -ForegroundColor Magenta

Write-Info "Ingress IP: $IngressIP"
Write-Info "Order Service: $OrderServiceUrl"
Write-Info "Inventory Service: $InventoryServiceUrl"
Write-Host ""

# ============================================================================
# Scenario: OOM (Out of Memory) - Triggers sre-demo-container-oom-alert
# ============================================================================
function Invoke-OOMScenario {
    Write-Warn "=== TRIGGERING OOM SCENARIO ==="
    Write-Info "This will cause the container to run out of memory and get OOMKilled"
    Write-Info "Alert: sre-demo-container-oom-alert (Severity 1 - Critical)"
    Write-Host ""

    # Create a pod that will consume all memory and get OOMKilled
    $oomPodYaml = @"
apiVersion: v1
kind: Pod
metadata:
  name: oom-test-pod
  namespace: sre-demo
  labels:
    app: oom-test
spec:
  containers:
  - name: oom-container
    image: python:3.9-slim
    command: ["python", "-c"]
    args:
    - |
      import sys
      data = []
      print("Starting memory consumption...")
      sys.stdout.flush()
      while True:
          # Allocate 100MB chunks
          data.append('X' * (100 * 1024 * 1024))
          print(f"Allocated {len(data) * 100}MB")
          sys.stdout.flush()
    resources:
      limits:
        memory: "128Mi"
      requests:
        memory: "64Mi"
  restartPolicy: Never
"@

    Write-Info "Creating OOM test pod..."
    $oomPodYaml | kubectl apply -f -
    
    Write-Info "Waiting for OOM event (this may take 30-60 seconds)..."
    Start-Sleep -Seconds 10
    
    # Monitor the pod status
    for ($i = 1; $i -le 6; $i++) {
        $podStatus = kubectl get pod oom-test-pod -n sre-demo -o jsonpath='{.status.containerStatuses[0].state}' 2>$null
        Write-Info "Pod status check $i/6: $podStatus"
        
        $events = kubectl get events -n sre-demo --field-selector involvedObject.name=oom-test-pod -o jsonpath='{.items[*].reason}' 2>$null
        if ($events -match "OOMKilled") {
            Write-Success "OOMKilled event detected!"
            break
        }
        Start-Sleep -Seconds 10
    }

    Write-Host ""
    Write-Info "Checking events for OOM:"
    kubectl get events -n sre-demo --field-selector involvedObject.name=oom-test-pod --sort-by='.lastTimestamp'
    
    Write-Host ""
    Write-Success "OOM scenario triggered. Check Azure Monitor for alert firing."
    Write-Info "The Azure SRE Agent should detect this and provide remediation advice."
}

# ============================================================================
# Scenario: Application Errors - Triggers sre-demo-app-error-alert
# ============================================================================
function Invoke-AppErrorsScenario {
    Write-Warn "=== TRIGGERING APPLICATION ERROR SCENARIO ==="
    Write-Info "This will generate multiple error logs in the application"
    Write-Info "Alert: sre-demo-app-error-alert (Severity 2 - Warning)"
    Write-Host ""

    Write-Info "Injecting errors into Order Service..."
    
    # Call non-existent endpoints to generate 404 errors
    Write-Info "Generating 404 errors..."
    for ($i = 1; $i -le 10; $i++) {
        try {
            Invoke-RestMethod -Uri "$OrderServiceUrl/nonexistent/path/$i" -Method GET -ErrorAction SilentlyContinue
        } catch {
            Write-Host "  Error request $i sent" -ForegroundColor Gray
        }
    }

    # Call endpoints that will trigger 500 errors
    Write-Info "Triggering 500 internal server errors..."
    for ($i = 1; $i -le 10; $i++) {
        try {
            $body = @{ invalid = "data"; causeError = $true } | ConvertTo-Json
            Invoke-RestMethod -Uri "$OrderServiceUrl/orders" -Method POST -Body $body -ContentType "application/json" -ErrorAction SilentlyContinue
        } catch {
            Write-Host "  Error request $i sent" -ForegroundColor Gray
        }
    }

    # Try to trigger chaos error endpoint if available
    Write-Info "Triggering chaos error injection..."
    try {
        Invoke-RestMethod -Uri "$OrderServiceUrl/chaos/error-rate" -Method POST -Body '{"rate": 1.0}' -ContentType "application/json" -ErrorAction SilentlyContinue
    } catch {}

    # Generate more requests to trigger errors
    Write-Info "Sending requests to generate errors in logs..."
    for ($i = 1; $i -le 20; $i++) {
        try {
            Invoke-RestMethod -Uri "$OrderServiceUrl/orders/invalid-order-$i" -Method GET -ErrorAction SilentlyContinue
        } catch {
            Write-Host "  Error request $i sent" -ForegroundColor Gray
        }
    }

    Write-Host ""
    Write-Info "Checking recent container logs for errors..."
    kubectl logs -n sre-demo -l app=order-service --tail=20 | Select-String -Pattern "error|Error|ERROR|exception" | Select-Object -First 10
    
    Write-Host ""
    Write-Success "App error scenario triggered. Check Azure Monitor for alert firing."
}

# ============================================================================
# Scenario: Pod Crash/Restart - Triggers sre-demo-pod-restart-alert
# ============================================================================
function Invoke-PodCrashScenario {
    Write-Warn "=== TRIGGERING POD CRASH/RESTART SCENARIO ==="
    Write-Info "This will cause the pod to crash and restart multiple times"
    Write-Info "Alert: sre-demo-pod-restart-alert (Severity 2 - Warning)"
    Write-Info "Alert: sre-demo-pod-failed-alert (Severity 1 - Critical)"
    Write-Host ""

    # Create a pod that will crash repeatedly
    $crashPodYaml = @"
apiVersion: v1
kind: Pod
metadata:
  name: crash-loop-test
  namespace: sre-demo
  labels:
    app: crash-loop-test
spec:
  containers:
  - name: crash-container
    image: busybox
    command: ["/bin/sh", "-c"]
    args:
    - |
      echo "Container starting..."
      echo "ERROR: Simulated application failure"
      echo "Exception: CriticalServiceFailure - Cannot connect to database"
      sleep 5
      echo "FATAL: Application crashed!"
      exit 1
  restartPolicy: Always
"@

    Write-Info "Creating crash-loop test pod..."
    $crashPodYaml | kubectl apply -f -
    
    Write-Info "Monitoring pod restarts (will restart multiple times)..."
    for ($i = 1; $i -le 8; $i++) {
        Start-Sleep -Seconds 15
        $restarts = kubectl get pod crash-loop-test -n sre-demo -o jsonpath='{.status.containerStatuses[0].restartCount}' 2>$null
        $status = kubectl get pod crash-loop-test -n sre-demo -o jsonpath='{.status.phase}' 2>$null
        Write-Info "Check $i/8 - Restarts: $restarts, Status: $status"
        
        if ([int]$restarts -ge 3) {
            Write-Success "Pod has restarted $restarts times - alert threshold reached!"
            break
        }
    }

    Write-Host ""
    Write-Info "Pod status:"
    kubectl get pod crash-loop-test -n sre-demo
    
    Write-Host ""
    Write-Info "Recent events:"
    kubectl get events -n sre-demo --field-selector involvedObject.name=crash-loop-test --sort-by='.lastTimestamp' | Select-Object -Last 10
    
    Write-Host ""
    Write-Success "Pod crash scenario triggered. Check Azure Monitor for alert firing."
}

# ============================================================================
# Scenario: Memory Leak - Triggers high memory usage
# ============================================================================
function Invoke-MemoryLeakScenario {
    Write-Warn "=== TRIGGERING MEMORY LEAK SCENARIO ==="
    Write-Info "This will cause gradual memory consumption in Order Service"
    Write-Info "Expected: High memory usage detected by Container Insights"
    Write-Host ""

    Write-Info "Activating memory leak in Order Service..."
    try {
        $response = Invoke-RestMethod -Uri "$OrderServiceUrl/chaos/memory-leak" -Method POST -ErrorAction Stop
        Write-Success "Memory leak activated: $($response | ConvertTo-Json -Compress)"
    } catch {
        Write-Err "Failed to activate via API, trying direct pod exec..."
    }

    Write-Info "Memory leak will accumulate over time. Monitor with:"
    Write-Host "  kubectl top pods -n sre-demo" -ForegroundColor Yellow
    
    Write-Host ""
    Write-Success "Memory leak scenario triggered."
}

# ============================================================================
# Scenario: CPU Spike - Triggers high CPU usage
# ============================================================================
function Invoke-CpuSpikeScenario {
    Write-Warn "=== TRIGGERING CPU SPIKE SCENARIO ==="
    Write-Info "This will cause high CPU usage"
    Write-Info "Alert: aks-node-cpu-high (Severity 2 - Warning)"
    Write-Host ""

    # Create a CPU stress pod
    $cpuStressPodYaml = @"
apiVersion: v1
kind: Pod
metadata:
  name: cpu-stress-test
  namespace: sre-demo
  labels:
    app: cpu-stress-test
spec:
  containers:
  - name: stress-container
    image: progrium/stress
    command: ["stress"]
    args: ["--cpu", "2", "--timeout", "300s"]
    resources:
      limits:
        cpu: "1"
      requests:
        cpu: "500m"
  restartPolicy: Never
"@

    Write-Info "Creating CPU stress test pod..."
    $cpuStressPodYaml | kubectl apply -f -
    
    Write-Info "CPU stress running for 5 minutes..."
    Write-Info "Monitor with: kubectl top pods -n sre-demo"
    
    Start-Sleep -Seconds 10
    kubectl top pods -n sre-demo 2>$null
    
    Write-Host ""
    Write-Success "CPU spike scenario triggered."
}

# ============================================================================
# Scenario: Reset - Clean up all test resources
# ============================================================================
function Invoke-ResetScenario {
    Write-Warn "=== RESETTING ALL CHAOS SCENARIOS ==="
    Write-Host ""

    Write-Info "Deleting test pods..."
    kubectl delete pod oom-test-pod -n sre-demo --ignore-not-found=true
    kubectl delete pod crash-loop-test -n sre-demo --ignore-not-found=true
    kubectl delete pod cpu-stress-test -n sre-demo --ignore-not-found=true

    Write-Info "Resetting chaos state in Order Service..."
    try {
        Invoke-RestMethod -Uri "$OrderServiceUrl/chaos/reset" -Method POST -ErrorAction SilentlyContinue
    } catch {}

    Write-Info "Resetting chaos state in Inventory Service..."
    try {
        Invoke-RestMethod -Uri "$InventoryServiceUrl/chaos/reset" -Method POST -ErrorAction SilentlyContinue
    } catch {}

    Write-Host ""
    Write-Info "Current pods in sre-demo namespace:"
    kubectl get pods -n sre-demo
    
    Write-Host ""
    Write-Success "All chaos scenarios reset."
}

# ============================================================================
# Scenario: Status - Check current state
# ============================================================================
function Invoke-StatusScenario {
    Write-Info "=== CHECKING CURRENT STATUS ==="
    Write-Host ""

    Write-Info "Pods in sre-demo namespace:"
    kubectl get pods -n sre-demo -o wide
    
    Write-Host ""
    Write-Info "Recent events:"
    kubectl get events -n sre-demo --sort-by='.lastTimestamp' | Select-Object -Last 15
    
    Write-Host ""
    Write-Info "Active Azure Monitor alerts:"
    az monitor metrics alert list -g AI --query "[?enabled==``true``].{Name:name, Severity:severity}" -o table
}

# ============================================================================
# Execute Scenario
# ============================================================================

switch ($Scenario) {
    "oom" {
        Invoke-OOMScenario
    }
    "app-errors" {
        Invoke-AppErrorsScenario
    }
    "pod-crash" {
        Invoke-PodCrashScenario
    }
    "memory-leak" {
        Invoke-MemoryLeakScenario
    }
    "cpu-spike" {
        Invoke-CpuSpikeScenario
    }
    "all" {
        Write-Warn "Running ALL scenarios sequentially..."
        Write-Host ""
        
        Invoke-AppErrorsScenario
        Write-Host "`n" + "="*70 + "`n"
        
        Invoke-PodCrashScenario
        Write-Host "`n" + "="*70 + "`n"
        
        Invoke-OOMScenario
        Write-Host "`n" + "="*70 + "`n"
        
        Write-Success "All scenarios triggered!"
        Write-Info "Check Azure Monitor > Alerts for firing alerts"
        Write-Info "Azure SRE Agent (bfl-sre) should detect and analyze these issues"
    }
    "reset" {
        Invoke-ResetScenario
    }
    "status" {
        Invoke-StatusScenario
    }
}

Write-Host ""
Write-Host @"
╔═══════════════════════════════════════════════════════════════════╗
║                    NEXT STEPS                                     ║
╠═══════════════════════════════════════════════════════════════════╣
║  1. Go to Azure Portal > Monitor > Alerts                         ║
║  2. Check for firing alerts in resource group 'AI'                ║
║  3. Open Azure SRE Agent (bfl-sre) to see detected issues         ║
║  4. Review recommendations and remediation steps                   ║
║                                                                   ║
║  Log Analytics queries:                                           ║
║  - KubePodInventory | where Namespace == 'sre-demo'               ║
║  - KubeEvents | where Namespace == 'sre-demo'                     ║
║  - ContainerLog | where _ResourceId contains 'bfl-sre-aks'        ║
╚═══════════════════════════════════════════════════════════════════╝
"@ -ForegroundColor Cyan
