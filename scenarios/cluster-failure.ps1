<#
.SYNOPSIS
    Cluster-level failure injection scenarios for SRE Agent Demo

.DESCRIPTION
    This script triggers AKS cluster-level chaos scenarios to demonstrate
    the Azure SRE Agent's ability to detect, diagnose, and remediate cluster issues.

.PARAMETER Scenario
    The failure scenario to trigger:
    - node-pressure: Simulate node resource pressure
    - node-cordon: Cordon a node (make unschedulable)
    - disk-pressure: Create disk pressure on nodes
    - network-policy: Apply restrictive network policy
    - resource-exhaustion: Deploy resource-hungry pods
    - pending-pods: Create pods that can't be scheduled
    - reset: Clean up all cluster chaos

.EXAMPLE
    .\cluster-failure.ps1 -Scenario node-pressure
    .\cluster-failure.ps1 -Scenario reset
#>

param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('node-pressure', 'node-cordon', 'disk-pressure', 'network-policy', 'resource-exhaustion', 'pending-pods', 'reset', 'status')]
    [string]$Scenario,
    
    [string]$Namespace = "sre-demo"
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
║        Azure SRE Agent Demo - Cluster Failure Injection       ║
║                    Scenario: $($Scenario.PadRight(27))             ║
╚═══════════════════════════════════════════════════════════════╝
"@ -ForegroundColor Magenta

# Helper function to apply YAML from string
function Apply-YamlManifest {
    param([string]$Yaml)
    $tempFile = [System.IO.Path]::GetTempFileName() + ".yaml"
    $Yaml | Out-File -FilePath $tempFile -Encoding UTF8
    kubectl apply -f $tempFile
    Remove-Item $tempFile
}

# Helper function to delete YAML from string
function Delete-YamlManifest {
    param([string]$Yaml)
    $tempFile = [System.IO.Path]::GetTempFileName() + ".yaml"
    $Yaml | Out-File -FilePath $tempFile -Encoding UTF8
    kubectl delete -f $tempFile --ignore-not-found=true
    Remove-Item $tempFile
}

# Stress test pod manifest
$StressPodYaml = @"
apiVersion: v1
kind: Pod
metadata:
  name: stress-test-pod
  namespace: $Namespace
  labels:
    app: chaos-stress
    sre-chaos: "true"
spec:
  containers:
  - name: stress
    image: progrium/stress
    resources:
      requests:
        memory: "2Gi"
        cpu: "1000m"
      limits:
        memory: "4Gi"
        cpu: "2000m"
    args:
    - "--vm"
    - "2"
    - "--vm-bytes"
    - "1G"
    - "--timeout"
    - "600s"
  restartPolicy: Never
"@

# Resource exhaustion deployment
$ResourceExhaustionYaml = @"
apiVersion: apps/v1
kind: Deployment
metadata:
  name: resource-hog
  namespace: $Namespace
  labels:
    app: resource-hog
    sre-chaos: "true"
spec:
  replicas: 10
  selector:
    matchLabels:
      app: resource-hog
  template:
    metadata:
      labels:
        app: resource-hog
        sre-chaos: "true"
    spec:
      containers:
      - name: resource-hog
        image: progrium/stress
        resources:
          requests:
            memory: "1Gi"
            cpu: "500m"
          limits:
            memory: "2Gi"
            cpu: "1000m"
        args:
        - "--vm"
        - "1"
        - "--vm-bytes"
        - "512M"
        - "--timeout"
        - "3600s"
      nodeSelector:
        workload: sre-demo-apps
"@

# Unschedulable pods (impossible resource requests)
$PendingPodsYaml = @"
apiVersion: apps/v1
kind: Deployment
metadata:
  name: pending-deployment
  namespace: $Namespace
  labels:
    app: pending-pods
    sre-chaos: "true"
spec:
  replicas: 5
  selector:
    matchLabels:
      app: pending-pods
  template:
    metadata:
      labels:
        app: pending-pods
        sre-chaos: "true"
    spec:
      containers:
      - name: pending
        image: nginx:alpine
        resources:
          requests:
            memory: "100Gi"
            cpu: "50"
          limits:
            memory: "100Gi"
            cpu: "50"
      nodeSelector:
        nonexistent-label: "true"
"@

# Restrictive network policy
$NetworkPolicyYaml = @"
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: chaos-deny-all
  namespace: $Namespace
  labels:
    sre-chaos: "true"
spec:
  podSelector:
    matchLabels:
      tier: backend
  policyTypes:
  - Ingress
  - Egress
  ingress: []
  egress: []
"@

# Disk pressure pod (creates large files)
$DiskPressureYaml = @"
apiVersion: v1
kind: Pod
metadata:
  name: disk-pressure-pod
  namespace: $Namespace
  labels:
    app: disk-pressure
    sre-chaos: "true"
spec:
  containers:
  - name: disk-filler
    image: alpine
    command: ["/bin/sh", "-c"]
    args:
    - |
      echo "Starting disk pressure simulation..."
      dd if=/dev/zero of=/data/largefile bs=1M count=5000
      echo "Created 5GB file"
      sleep 3600
    volumeMounts:
    - name: data-volume
      mountPath: /data
  volumes:
  - name: data-volume
    emptyDir: {}
  restartPolicy: Never
"@

# Execute scenario
switch ($Scenario) {
    "node-pressure" {
        Write-Warning "TRIGGERING NODE PRESSURE SCENARIO"
        Write-Info "Deploying stress test pod to consume node resources"
        Write-Info "Expected SRE Agent Response: Detect node pressure → Analyze resource usage → Recommend scaling"
        
        Apply-YamlManifest -Yaml $StressPodYaml
        Write-Success "Stress test pod deployed"
        
        Write-Info @"

MONITORING TIPS:
- Watch node conditions: kubectl describe nodes | grep -A5 Conditions
- Check node resources: kubectl top nodes
- Watch for taints: kubectl get nodes -o jsonpath='{.items[*].spec.taints}'
- SRE Agent should detect node pressure within 3-5 minutes
"@
    }
    
    "node-cordon" {
        Write-Warning "TRIGGERING NODE CORDON SCENARIO"
        Write-Info "Cordoning a user pool node to make it unschedulable"
        Write-Info "Expected SRE Agent Response: Detect reduced capacity → Analyze workload distribution"
        
        # Get a user pool node
        $nodes = kubectl get nodes -l nodepool-type=user -o jsonpath='{.items[0].metadata.name}'
        if ($nodes) {
            kubectl cordon $nodes
            Write-Success "Node $nodes cordoned (unschedulable)"
            
            Write-Info @"

MONITORING TIPS:
- View cordoned nodes: kubectl get nodes
- Watch pod distribution: kubectl get pods -n $Namespace -o wide
- Check scheduling events: kubectl get events -n $Namespace
- To uncordon: kubectl uncordon $nodes
"@
        }
        else {
            Write-Error "No user pool nodes found"
        }
    }
    
    "disk-pressure" {
        Write-Warning "TRIGGERING DISK PRESSURE SCENARIO"
        Write-Info "Creating a pod that fills disk space"
        Write-Info "Expected SRE Agent Response: Detect DiskPressure → Identify disk consumers → Recommend cleanup"
        
        Apply-YamlManifest -Yaml $DiskPressureYaml
        Write-Success "Disk pressure pod deployed"
        
        Write-Info @"

MONITORING TIPS:
- Watch node conditions: kubectl describe nodes | grep -i disk
- Check pod status: kubectl get pod disk-pressure-pod -n $Namespace
- View disk usage in Container Insights
"@
    }
    
    "network-policy" {
        Write-Warning "TRIGGERING NETWORK POLICY SCENARIO"
        Write-Info "Applying restrictive network policy to block all traffic"
        Write-Info "Expected SRE Agent Response: Detect connectivity failures → Analyze network policies → Identify blocking rule"
        
        Apply-YamlManifest -Yaml $NetworkPolicyYaml
        Write-Success "Restrictive network policy applied"
        
        Write-Info @"

MONITORING TIPS:
- Test connectivity: kubectl exec -n $Namespace deploy/order-service -- curl -s inventory-service:8080/health
- View policies: kubectl get networkpolicies -n $Namespace
- Check application logs for connection errors
"@
    }
    
    "resource-exhaustion" {
        Write-Warning "TRIGGERING RESOURCE EXHAUSTION SCENARIO"
        Write-Info "Deploying 10 resource-hungry pods to exhaust cluster capacity"
        Write-Info "Expected SRE Agent Response: Detect resource pressure → Recommend cluster autoscaling"
        
        Apply-YamlManifest -Yaml $ResourceExhaustionYaml
        Write-Success "Resource exhaustion deployment created"
        
        Write-Info @"

MONITORING TIPS:
- Watch pod status: kubectl get pods -n $Namespace -l app=resource-hog
- Check pending pods: kubectl get pods -n $Namespace --field-selector=status.phase=Pending
- View cluster autoscaler logs: kubectl logs -n kube-system -l app=cluster-autoscaler
"@
    }
    
    "pending-pods" {
        Write-Warning "TRIGGERING PENDING PODS SCENARIO"
        Write-Info "Creating pods with impossible resource requests"
        Write-Info "Expected SRE Agent Response: Detect scheduling failures → Analyze constraints → Provide resolution"
        
        Apply-YamlManifest -Yaml $PendingPodsYaml
        Write-Success "Pending pods deployment created"
        
        Write-Info @"

MONITORING TIPS:
- Watch pending pods: kubectl get pods -n $Namespace -l app=pending-pods
- Check events: kubectl describe pods -n $Namespace -l app=pending-pods | grep -A10 Events
- View scheduling failures in Azure Monitor
"@
    }
    
    "reset" {
        Write-Info "RESETTING ALL CLUSTER CHAOS CONDITIONS"
        
        # Delete chaos resources
        kubectl delete deployment resource-hog -n $Namespace --ignore-not-found=true
        kubectl delete deployment pending-deployment -n $Namespace --ignore-not-found=true
        kubectl delete pod stress-test-pod -n $Namespace --ignore-not-found=true
        kubectl delete pod disk-pressure-pod -n $Namespace --ignore-not-found=true
        kubectl delete networkpolicy chaos-deny-all -n $Namespace --ignore-not-found=true
        
        # Uncordon all nodes
        $cordonedNodes = kubectl get nodes -o jsonpath='{.items[?(@.spec.unschedulable==true)].metadata.name}'
        if ($cordonedNodes) {
            foreach ($node in $cordonedNodes.Split(" ")) {
                if ($node) {
                    kubectl uncordon $node
                    Write-Success "Node $node uncordoned"
                }
            }
        }
        
        # Delete all chaos-labeled resources
        kubectl delete all -n $Namespace -l sre-chaos=true --ignore-not-found=true
        
        Write-Success "All cluster chaos conditions have been cleaned up"
    }
    
    "status" {
        Write-Info "CHECKING CLUSTER CHAOS STATUS"
        
        Write-Host "`n--- Chaos Resources ---" -ForegroundColor Cyan
        kubectl get all -n $Namespace -l sre-chaos=true
        
        Write-Host "`n--- Node Status ---" -ForegroundColor Cyan
        kubectl get nodes -o wide
        
        Write-Host "`n--- Pending Pods ---" -ForegroundColor Cyan
        kubectl get pods -n $Namespace --field-selector=status.phase=Pending
        
        Write-Host "`n--- Network Policies ---" -ForegroundColor Cyan
        kubectl get networkpolicies -n $Namespace
    }
}

Write-Host @"

╔═══════════════════════════════════════════════════════════════╗
║  Monitor the SRE Agent (bfl-sre) in Azure Portal for alerts!  ║
║  Resource Group: AI                                            ║
║  Check: Azure Monitor > Alerts                                 ║
╚═══════════════════════════════════════════════════════════════╝
"@ -ForegroundColor Magenta
