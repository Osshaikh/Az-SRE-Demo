# Azure SRE Agent Demo Runbook
## Baja Finserver CTO Presentation

---

## 📋 Table of Contents
1. [Executive Summary](#executive-summary)
2. [Pre-Demo Setup](#pre-demo-setup)
3. [Demo Flow](#demo-flow)
4. [Scenario 1: Application Memory Leak](#scenario-1-application-memory-leak)
5. [Scenario 2: CPU Spike & Auto-Scaling](#scenario-2-cpu-spike--auto-scaling)
6. [Scenario 3: Service Dependency Timeout](#scenario-3-service-dependency-timeout)
7. [Scenario 4: Pod Crash Loop](#scenario-4-pod-crash-loop)
8. [Scenario 5: Cluster Node Issues](#scenario-5-cluster-node-issues)
9. [Scenario 6: Resource Exhaustion](#scenario-6-resource-exhaustion)
10. [Cleanup](#cleanup)
11. [Troubleshooting](#troubleshooting)

---

## Executive Summary

This demo showcases the **Azure SRE Agent (`bfl-sre`)** capabilities for automated:
- 🔍 **Incident Detection** - Real-time monitoring and alerting
- 🔬 **Root Cause Analysis** - AI-powered diagnostics
- 🔧 **Automated Remediation** - Self-healing recommendations and actions

### Architecture Overview

```
┌─────────────────────────────────────────────────────────────┐
│                    Azure SRE Agent (bfl-sre)                │
│                      Resource Group: AI                      │
├─────────────────────────────────────────────────────────────┤
│                                                             │
│  ┌─────────────┐    Alerts    ┌──────────────────────────┐ │
│  │ Azure       │◄────────────►│ Action Groups            │ │
│  │ Monitor     │              │ (Webhook + Email)        │ │
│  └──────┬──────┘              └──────────────────────────┘ │
│         │                                                   │
│         │ Logs & Metrics                                    │
│         │                                                   │
│  ┌──────▼──────────────────────────────────────────────┐   │
│  │            Azure Kubernetes Service (AKS)            │   │
│  │  ┌─────────────────┐      ┌─────────────────┐       │   │
│  │  │  Order Service  │──────│Inventory Service│       │   │
│  │  │    (Node.js)    │      │    (Python)     │       │   │
│  │  └─────────────────┘      └─────────────────┘       │   │
│  └──────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────┘
```

---

## Pre-Demo Setup

### 30 Minutes Before Demo

1. **Verify Infrastructure is Running**
   ```powershell
   # Check Azure resources
   az resource list --resource-group AI --output table
   
   # Verify AKS cluster
   kubectl get nodes
   kubectl get pods -n sre-demo
   ```

2. **Set Up Port Forwarding**
   ```powershell
   # Terminal 1 - Order Service
   kubectl port-forward -n sre-demo svc/order-service 3000:3000
   
   # Terminal 2 - Inventory Service
   kubectl port-forward -n sre-demo svc/inventory-service 8080:8080
   ```

3. **Verify Services are Healthy**
   ```powershell
   curl http://localhost:3000/health
   curl http://localhost:8080/health
   ```

4. **Open Browser Tabs**
   - Azure Portal > Resource Group: AI > Monitor > Alerts
   - Azure Portal > Log Analytics Workspace > Logs
   - Azure Portal > AKS Cluster > Workloads

5. **Reset Any Previous Chaos**
   ```powershell
   .\scenarios\app-failure.ps1 -Scenario reset
   .\scenarios\cluster-failure.ps1 -Scenario reset
   ```

---

## Demo Flow

| Time | Scenario | SRE Agent Action | Talking Points |
|------|----------|------------------|----------------|
| 0:00 | Introduction | - | Architecture overview |
| 0:05 | Memory Leak | Detect → Diagnose → Recommend restart | Real-time detection |
| 0:15 | CPU Spike | Detect → Analyze → Suggest scaling | Auto-scaling integration |
| 0:25 | Timeout | Detect → Trace → Circuit breaker | Service mesh insights |
| 0:35 | Crash Loop | Detect → Log analysis → Root cause | AI-powered analysis |
| 0:45 | Node Issues | Detect → Health check → Remediate | Infrastructure awareness |
| 0:55 | Q&A | - | - |

---

## Scenario 1: Application Memory Leak

### 🎯 Objective
Demonstrate SRE Agent's ability to detect memory leaks and recommend remediation.

### 📝 Script for Presenter

> "Let me show you how our SRE Agent handles a common production issue - a memory leak in our Order Service."

### 🔨 Steps

1. **Show Current State**
   ```powershell
   # Show current memory usage
   kubectl top pods -n sre-demo
   curl http://localhost:3000/health | jq '.memory'
   ```

2. **Trigger Memory Leak**
   ```powershell
   .\scenarios\app-failure.ps1 -Scenario memory-leak
   ```

3. **Watch Memory Grow** (in Azure Portal or terminal)
   ```powershell
   # Watch memory increase
   while ($true) { 
     $health = Invoke-RestMethod http://localhost:3000/health
     Write-Host "$(Get-Date -Format 'HH:mm:ss') - Heap: $($health.memory.heapUsed)"
     Start-Sleep 5
   }
   ```

4. **Point Out SRE Agent Alert** (Azure Portal)
   - Navigate to: Azure Portal > Monitor > Alerts
   - Show: "SRE: High Memory Usage in Containers" alert
   - Highlight: Custom properties with remediation hints

5. **Show SRE Agent Analysis**
   > "The SRE Agent has detected abnormal memory growth and is recommending a pod restart to recover."

6. **Reset for Next Scenario**
   ```powershell
   .\scenarios\app-failure.ps1 -Scenario reset
   ```

### 💬 Key Talking Points
- Real-time memory monitoring via Container Insights
- Automatic threshold-based alerting
- Actionable remediation recommendations
- No manual intervention required for detection

---

## Scenario 2: CPU Spike & Auto-Scaling

### 🎯 Objective
Show how SRE Agent detects CPU pressure and works with HPA for auto-scaling.

### 📝 Script for Presenter

> "Now let's see how the SRE Agent handles sudden CPU spikes and coordinates with Kubernetes auto-scaling."

### 🔨 Steps

1. **Show Current CPU & Pod Count**
   ```powershell
   kubectl top pods -n sre-demo
   kubectl get hpa -n sre-demo
   ```

2. **Trigger CPU Spike**
   ```powershell
   .\scenarios\app-failure.ps1 -Scenario cpu-spike
   ```

3. **Generate Load**
   ```powershell
   # Generate traffic to trigger CPU usage
   for ($i = 1; $i -le 50; $i++) {
     Invoke-RestMethod -Method POST -Uri "http://localhost:3000/orders" `
       -ContentType "application/json" `
       -Body '{"customerId":"test","items":[{"productId":"PROD-001","quantity":1}]}'
   }
   ```

4. **Watch HPA Scale Up**
   ```powershell
   kubectl get hpa -n sre-demo -w
   ```

5. **Show SRE Agent Alert**
   - Navigate to: Azure Portal > Monitor > Alerts
   - Show: "SRE: High CPU Usage in Containers" alert

6. **Point Out Auto-Scaling**
   > "Notice how the HPA automatically scaled our deployment while the SRE Agent alerted us to investigate the root cause."

7. **Reset**
   ```powershell
   .\scenarios\app-failure.ps1 -Scenario reset
   ```

### 💬 Key Talking Points
- Integration with Kubernetes HPA
- SRE Agent provides context beyond just "scale up"
- Helps identify if scaling is the right solution or if there's an underlying issue

---

## Scenario 3: Service Dependency Timeout

### 🎯 Objective
Demonstrate distributed tracing and dependency analysis.

### 📝 Script for Presenter

> "In microservices, dependency failures are common. Let's see how the SRE Agent traces issues across service boundaries."

### 🔨 Steps

1. **Trigger Timeout Scenario**
   ```powershell
   .\scenarios\app-failure.ps1 -Scenario timeout
   ```

2. **Attempt to Create an Order**
   ```powershell
   # This will timeout
   Invoke-RestMethod -Method POST -Uri "http://localhost:3000/orders" `
     -ContentType "application/json" `
     -Body '{"customerId":"test","items":[{"productId":"PROD-001","quantity":1}]}' `
     -TimeoutSec 60
   ```

3. **Show Error in Logs**
   ```powershell
   kubectl logs -n sre-demo -l app=order-service --tail=20
   ```

4. **Show SRE Agent Correlation**
   - Navigate to: Log Analytics > Logs
   - Run query:
   ```kusto
   ContainerLog
   | where LogEntry contains "timeout" or LogEntry contains "ETIMEDOUT"
   | project TimeGenerated, ContainerID, LogEntry
   | order by TimeGenerated desc
   ```

5. **Discuss Circuit Breaker Recommendation**
   > "The SRE Agent has identified the dependency timeout and suggests implementing a circuit breaker pattern."

6. **Reset**
   ```powershell
   .\scenarios\app-failure.ps1 -Scenario reset
   ```

### 💬 Key Talking Points
- Cross-service correlation
- Distributed tracing integration
- Actionable architecture recommendations

---

## Scenario 4: Pod Crash Loop

### 🎯 Objective
Show how SRE Agent analyzes crash loops and identifies root causes.

### 📝 Script for Presenter

> "Let's look at the most dreaded Kubernetes status - CrashLoopBackOff - and how our SRE Agent handles it."

### 🔨 Steps

1. **Trigger Crash**
   ```powershell
   .\scenarios\app-failure.ps1 -Scenario crash-loop
   ```

2. **Watch Pod Status**
   ```powershell
   kubectl get pods -n sre-demo -w
   ```

3. **Show CrashLoopBackOff**
   ```powershell
   kubectl describe pod -n sre-demo -l app=order-service | Select-String -Pattern "CrashLoopBackOff|Restart Count"
   ```

4. **Show SRE Agent Alert**
   - Navigate to: Azure Portal > Monitor > Alerts
   - Show: "SRE: Pod Crash Loop Detected" alert

5. **Show Log Analysis**
   ```kusto
   ContainerLog
   | where LogEntry contains "CHAOS" or LogEntry contains "crash"
   | project TimeGenerated, ContainerID, LogEntry
   | order by TimeGenerated desc
   ```

6. **Highlight Root Cause Identification**
   > "The SRE Agent analyzed the logs and identified the deliberate crash. In a real scenario, it would pinpoint issues like null pointer exceptions, out of memory errors, or configuration problems."

### 💬 Key Talking Points
- Automatic log analysis
- Pattern recognition for common failure modes
- Historical correlation with recent changes

---

## Scenario 5: Cluster Node Issues

### 🎯 Objective
Demonstrate infrastructure-level monitoring and remediation.

### 📝 Script for Presenter

> "Now let's move to cluster-level issues. What happens when a node becomes unhealthy?"

### 🔨 Steps

1. **Show Current Node Status**
   ```powershell
   kubectl get nodes -o wide
   ```

2. **Cordon a Node**
   ```powershell
   .\scenarios\cluster-failure.ps1 -Scenario node-cordon
   ```

3. **Show Impact on Workloads**
   ```powershell
   kubectl get pods -n sre-demo -o wide
   ```

4. **Show SRE Agent Alert**
   - Navigate to: Azure Portal > Monitor > Alerts
   - Show node-related alerts

5. **Demonstrate Pod Rescheduling**
   > "Kubernetes automatically reschedules pods, but the SRE Agent provides visibility into why and recommends proactive measures."

6. **Reset**
   ```powershell
   .\scenarios\cluster-failure.ps1 -Scenario reset
   ```

### 💬 Key Talking Points
- Infrastructure awareness
- Proactive capacity management
- Integration with Azure node health

---

## Scenario 6: Resource Exhaustion

### 🎯 Objective
Show cluster autoscaling and resource management.

### 📝 Script for Presenter

> "Finally, let's see how the SRE Agent handles cluster-wide resource exhaustion."

### 🔨 Steps

1. **Deploy Resource-Hungry Pods**
   ```powershell
   .\scenarios\cluster-failure.ps1 -Scenario resource-exhaustion
   ```

2. **Watch Pending Pods**
   ```powershell
   kubectl get pods -n sre-demo -w
   ```

3. **Show Cluster Autoscaler Activity**
   ```powershell
   kubectl logs -n kube-system -l app=cluster-autoscaler --tail=50
   ```

4. **Show SRE Agent Recommendations**
   > "The SRE Agent not only alerts on resource pressure but also recommends whether to scale the cluster or optimize workload resource requests."

5. **Reset**
   ```powershell
   .\scenarios\cluster-failure.ps1 -Scenario reset
   ```

### 💬 Key Talking Points
- Cluster-wide visibility
- Cost optimization recommendations
- Right-sizing suggestions

---

## Cleanup

After the demo, clean up all chaos conditions:

```powershell
# Reset application chaos
.\scenarios\app-failure.ps1 -Scenario reset

# Reset cluster chaos
.\scenarios\cluster-failure.ps1 -Scenario reset

# Verify clean state
kubectl get pods -n sre-demo
kubectl get nodes
```

---

## Troubleshooting

### Port Forwarding Issues
```powershell
# Kill existing port-forwards
Get-Process -Name kubectl -ErrorAction SilentlyContinue | Stop-Process -Force
```

### Pods Not Starting
```powershell
kubectl describe pod -n sre-demo <pod-name>
kubectl logs -n sre-demo <pod-name>
```

### Alerts Not Firing
```powershell
# Check alert rules
az monitor scheduled-query list --resource-group AI --output table

# Check Log Analytics connectivity
kubectl logs -n kube-system -l component=oms-agent
```

### ACR Pull Issues
```powershell
# Verify ACR access
az acr repository list --name bflsreacr --output table
kubectl describe pod -n sre-demo <pod-name> | Select-String "ImagePull"
```

---

## Contact

For issues with this demo:
- SRE Team: sre-alerts@baja-finserver.com
- Resource Group: AI
- SRE Agent: bfl-sre

---

*Last Updated: $(Get-Date -Format 'yyyy-MM-dd')*
