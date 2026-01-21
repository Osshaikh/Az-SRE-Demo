# Azure SRE Agent Incident Response Plans
# Resource Group: AI
# SRE Agent: bfl-sre
# AKS Cluster: bfl-sre-aks
# Log Analytics: bfl-sre-logs

## Overview

This document contains incident response plans for the Azure SRE Agent (bfl-sre) to handle
alerts from the SRE Demo applications running on AKS. Each plan defines:
- Alert trigger conditions
- Diagnostic queries to run
- Root cause analysis steps
- Mitigation actions
- Escalation criteria

---

## IRP-001: Container OOM Kill

**Alert Name:** `sre-demo-container-oom-alert`
**Severity:** 1 (Critical)
**Trigger:** Container terminated due to Out of Memory (OOMKilled)

### Detection Query
```kusto
KubeEvents
| where Namespace == 'sre-demo'
| where Reason == 'OOMKilled' or Message contains 'OOMKilled'
| summarize OOMCount = count() by Name, Reason, Message, TimeGenerated
| order by TimeGenerated desc
```

### Diagnostic Steps

1. **Identify affected pod and container:**
   ```kusto
   KubePodInventory
   | where Namespace == 'sre-demo'
   | where ContainerStatus == 'Terminated'
   | project TimeGenerated, Name, ContainerName, ContainerStatus, ContainerRestartCount
   | order by TimeGenerated desc
   ```

2. **Check memory usage trend before OOM:**
   ```kusto
   Perf
   | where ObjectName == 'K8SContainer'
   | where CounterName == 'memoryWorkingSetBytes'
   | where InstanceName contains 'sre-demo'
   | summarize AvgMemory = avg(CounterValue) by bin(TimeGenerated, 1m), InstanceName
   | order by TimeGenerated desc
   ```

3. **Review container resource limits:**
   ```bash
   kubectl describe pod <pod-name> -n sre-demo | grep -A5 "Limits:"
   kubectl describe pod <pod-name> -n sre-demo | grep -A5 "Requests:"
   ```

4. **Check for memory leak patterns in logs:**
   ```kusto
   ContainerLog
   | where _ResourceId contains 'bfl-sre-aks'
   | where LogEntry contains 'memory' or LogEntry contains 'heap' or LogEntry contains 'allocat'
   | order by TimeGenerated desc
   | take 50
   ```

### Root Cause Analysis

| Finding | Likely Cause |
|---------|--------------|
| Memory steadily increasing over time | Memory leak in application code |
| Sudden spike before OOM | Large request or batch processing |
| Memory limit too low vs actual usage | Under-provisioned container |
| Multiple containers OOM simultaneously | Node-level memory pressure |

### Mitigation Actions

**Immediate (Automated):**
1. Restart the affected pod to restore service:
   ```bash
   kubectl delete pod <pod-name> -n sre-demo
   ```

2. If pod keeps crashing, scale down and investigate:
   ```bash
   kubectl scale deployment <deployment-name> -n sre-demo --replicas=1
   ```

**Short-term:**
1. Increase memory limits if under-provisioned:
   ```bash
   kubectl set resources deployment/<deployment-name> -n sre-demo --limits=memory=512Mi
   ```

2. Add memory request to ensure guaranteed QoS:
   ```bash
   kubectl set resources deployment/<deployment-name> -n sre-demo --requests=memory=256Mi
   ```

**Long-term:**
1. Profile application memory usage
2. Fix memory leaks in application code
3. Implement Vertical Pod Autoscaler (VPA)
4. Add application-level memory monitoring

### Escalation Criteria
- OOM occurs more than 3 times in 1 hour
- Multiple different services affected
- Unable to restart pod successfully
- Memory leak confirmed but code fix required

---

## IRP-002: Pod Restart Alert

**Alert Name:** `sre-demo-pod-restart-alert`
**Severity:** 2 (Warning)
**Trigger:** Pod restart count exceeds 3

### Detection Query
```kusto
KubePodInventory
| where Namespace == 'sre-demo'
| where ContainerRestartCount > 3
| summarize RestartCount = sum(ContainerRestartCount) by Name, ContainerName, PodStatus
| order by RestartCount desc
```

### Diagnostic Steps

1. **Get restart timeline:**
   ```kusto
   KubePodInventory
   | where Namespace == 'sre-demo'
   | where ContainerRestartCount > 0
   | project TimeGenerated, Name, ContainerName, ContainerRestartCount, ContainerStatus
   | order by TimeGenerated desc
   ```

2. **Check pod events for crash reasons:**
   ```kusto
   KubeEvents
   | where Namespace == 'sre-demo'
   | where Reason in ('BackOff', 'Failed', 'Killing', 'Unhealthy')
   | project TimeGenerated, Name, Reason, Message
   | order by TimeGenerated desc
   ```

3. **Review container exit codes:**
   ```bash
   kubectl get pod <pod-name> -n sre-demo -o jsonpath='{.status.containerStatuses[*].lastState.terminated}'
   ```

4. **Check logs from previous container instance:**
   ```bash
   kubectl logs <pod-name> -n sre-demo --previous
   ```

### Root Cause Analysis

| Exit Code | Meaning | Likely Cause |
|-----------|---------|--------------|
| 0 | Success | Voluntary shutdown, check liveness probe |
| 1 | General error | Application error, check logs |
| 137 | SIGKILL (OOM) | Out of memory, see IRP-001 |
| 139 | SIGSEGV | Segmentation fault, code bug |
| 143 | SIGTERM | Graceful termination requested |

### Mitigation Actions

**Immediate (Automated):**
1. Check if deployment is in rollout:
   ```bash
   kubectl rollout status deployment/<deployment-name> -n sre-demo
   ```

2. If CrashLoopBackOff, check readiness:
   ```bash
   kubectl describe pod <pod-name> -n sre-demo | grep -A10 "Conditions:"
   ```

**Short-term:**
1. Rollback if recent deployment caused issue:
   ```bash
   kubectl rollout undo deployment/<deployment-name> -n sre-demo
   ```

2. Adjust probe thresholds if too aggressive:
   ```yaml
   livenessProbe:
     initialDelaySeconds: 30
     periodSeconds: 10
     failureThreshold: 5
   ```

**Long-term:**
1. Implement proper graceful shutdown handling
2. Add startup probes for slow-starting containers
3. Review and test probe configurations
4. Add circuit breakers for dependencies

### Escalation Criteria
- Restart rate exceeds 5 per 10 minutes
- All replicas of a service affected
- Rollback doesn't resolve issue
- No obvious cause in logs

---

## IRP-003: Pod Failed Alert

**Alert Name:** `sre-demo-pod-failed-alert`
**Severity:** 1 (Critical)
**Trigger:** Pod status is Failed or Unknown

### Detection Query
```kusto
KubePodInventory
| where Namespace == 'sre-demo'
| where PodStatus in ('Failed', 'Unknown') or ContainerStatus in ('Waiting', 'Terminated')
| summarize FailedCount = count() by Name, PodStatus, ContainerStatus
| order by FailedCount desc
```

### Diagnostic Steps

1. **Identify failed pods:**
   ```bash
   kubectl get pods -n sre-demo --field-selector=status.phase=Failed
   kubectl get pods -n sre-demo | grep -E 'Error|Failed|Unknown'
   ```

2. **Get detailed pod status:**
   ```bash
   kubectl describe pod <pod-name> -n sre-demo
   ```

3. **Check events for scheduling issues:**
   ```kusto
   KubeEvents
   | where Namespace == 'sre-demo'
   | where Reason in ('FailedScheduling', 'FailedMount', 'FailedAttachVolume', 'NodeNotReady')
   | project TimeGenerated, Name, Reason, Message
   | order by TimeGenerated desc
   ```

4. **Check node status:**
   ```bash
   kubectl get nodes -o wide
   kubectl describe node <node-name> | grep -A10 "Conditions:"
   ```

### Root Cause Analysis

| Pod Status | Container Status | Likely Cause |
|------------|------------------|--------------|
| Pending | Waiting | Scheduling issues, resource constraints |
| Failed | Terminated | Container crashed, see exit code |
| Unknown | Unknown | Node communication issue |
| Running | Waiting (CrashLoopBackOff) | Repeated crashes |

### Mitigation Actions

**Immediate (Automated):**
1. Force delete stuck pods:
   ```bash
   kubectl delete pod <pod-name> -n sre-demo --grace-period=0 --force
   ```

2. Recreate pod via deployment:
   ```bash
   kubectl rollout restart deployment/<deployment-name> -n sre-demo
   ```

**Short-term:**
1. If resource constraints, scale cluster:
   ```bash
   az aks scale -g AI -n bfl-sre-aks --node-count 3
   ```

2. If node issues, cordon and drain:
   ```bash
   kubectl cordon <node-name>
   kubectl drain <node-name> --ignore-daemonsets --delete-emptydir-data
   ```

**Long-term:**
1. Implement Pod Disruption Budgets
2. Configure node auto-repair
3. Add anti-affinity rules for HA
4. Set up cluster autoscaler

### Escalation Criteria
- More than 50% of replicas failed
- Node-level issues detected
- Unable to reschedule pods
- Multiple services affected

---

## IRP-004: Application Error Alert

**Alert Name:** `sre-demo-app-error-alert`
**Severity:** 2 (Warning)
**Trigger:** Application error logs exceed threshold (5+ errors)

### Detection Query
```kusto
ContainerLog
| where LogEntrySource == 'stderr'
| where _ResourceId contains 'bfl-sre-aks'
| where LogEntry contains 'error' or LogEntry contains 'Error' or LogEntry contains 'ERROR' 
    or LogEntry contains 'exception' or LogEntry contains 'Exception'
| summarize ErrorCount = count() by ContainerID, bin(TimeGenerated, 5m)
| order by TimeGenerated desc
```

### Diagnostic Steps

1. **Identify error patterns:**
   ```kusto
   ContainerLog
   | where _ResourceId contains 'bfl-sre-aks'
   | where LogEntry contains 'error' or LogEntry contains 'exception'
   | extend ErrorType = extract('(\\w+Error|\\w+Exception)', 1, LogEntry)
   | summarize Count = count() by ErrorType
   | order by Count desc
   ```

2. **Get error context:**
   ```kusto
   ContainerLog
   | where _ResourceId contains 'bfl-sre-aks'
   | where LogEntry contains 'error' or LogEntry contains 'exception'
   | project TimeGenerated, ContainerID, LogEntry
   | order by TimeGenerated desc
   | take 100
   ```

3. **Check error rate trend:**
   ```kusto
   ContainerLog
   | where _ResourceId contains 'bfl-sre-aks'
   | where LogEntry contains 'error' or LogEntry contains 'exception'
   | summarize ErrorCount = count() by bin(TimeGenerated, 5m)
   | render timechart
   ```

4. **Correlate with deployments:**
   ```kusto
   KubeEvents
   | where Namespace == 'sre-demo'
   | where Reason == 'Started' or Reason == 'Created'
   | project TimeGenerated, Name, Reason, Message
   | order by TimeGenerated desc
   ```

### Root Cause Analysis

| Error Pattern | Likely Cause |
|---------------|--------------|
| Connection refused/timeout | Dependency unavailable |
| 500 Internal Server Error | Application bug |
| NullPointerException / TypeError | Missing data or bad input |
| Authentication/Authorization errors | Token expired or permissions |
| Database errors | DB connection issues or query problems |

### Mitigation Actions

**Immediate (Automated):**
1. Check service dependencies:
   ```bash
   kubectl exec -it <pod-name> -n sre-demo -- curl -s http://inventory-service:8080/health
   ```

2. Check external dependencies (if applicable):
   ```bash
   kubectl exec -it <pod-name> -n sre-demo -- nslookup <external-service>
   ```

**Short-term:**
1. If deployment-related, rollback:
   ```bash
   kubectl rollout undo deployment/<deployment-name> -n sre-demo
   ```

2. If dependency issue, check dependent services:
   ```bash
   kubectl get pods -n sre-demo -l app=inventory-service
   kubectl logs -n sre-demo -l app=inventory-service --tail=50
   ```

**Long-term:**
1. Implement structured logging
2. Add error tracking (Application Insights)
3. Implement circuit breakers
4. Add retry logic with exponential backoff

### Escalation Criteria
- Error rate exceeds 10% of requests
- Errors persist after rollback
- Multiple services showing errors
- Customer-facing impact confirmed

---

## IRP-005: High Response Time Alert

**Alert Name:** `sre-demo-high-response-time`
**Severity:** 3 (Informational)
**Trigger:** Response times exceed 1000ms

### Detection Query
```kusto
ContainerLog
| where _ResourceId contains 'bfl-sre-aks'
| where LogEntry contains 'response_time' or LogEntry contains 'latency' or LogEntry contains 'duration'
| extend ResponseTime = extract('([0-9]+)ms', 1, LogEntry)
| where isnotempty(ResponseTime)
| where toint(ResponseTime) > 1000
| summarize SlowRequests = count(), AvgLatency = avg(toint(ResponseTime)) by bin(TimeGenerated, 5m)
| order by TimeGenerated desc
```

### Diagnostic Steps

1. **Identify slow endpoints:**
   ```kusto
   ContainerLog
   | where _ResourceId contains 'bfl-sre-aks'
   | where LogEntry contains 'Request completed' or LogEntry contains 'response'
   | extend Path = extract('"path":"([^"]+)"', 1, LogEntry)
   | extend Duration = extract('([0-9.]+)s"', 1, LogEntry)
   | where isnotempty(Duration)
   | summarize AvgDuration = avg(todouble(Duration)), Count = count() by Path
   | order by AvgDuration desc
   ```

2. **Check CPU and memory during slow period:**
   ```kusto
   Perf
   | where ObjectName == 'K8SContainer'
   | where InstanceName contains 'sre-demo'
   | where CounterName in ('cpuUsageNanoCores', 'memoryWorkingSetBytes')
   | summarize AvgValue = avg(CounterValue) by bin(TimeGenerated, 1m), CounterName, InstanceName
   | order by TimeGenerated desc
   ```

3. **Check for resource throttling:**
   ```bash
   kubectl top pods -n sre-demo
   kubectl describe pod <pod-name> -n sre-demo | grep -A5 "Limits:"
   ```

4. **Check dependency latency:**
   ```kusto
   ContainerLog
   | where _ResourceId contains 'bfl-sre-aks'
   | where LogEntry contains 'inventory' or LogEntry contains 'database' or LogEntry contains 'external'
   | order by TimeGenerated desc
   | take 50
   ```

### Root Cause Analysis

| Pattern | Likely Cause |
|---------|--------------|
| All endpoints slow | Resource constraint or dependency issue |
| Specific endpoint slow | Inefficient code path or query |
| Gradual degradation | Memory leak or connection pool exhaustion |
| Spike during specific times | Traffic surge or batch processing |

### Mitigation Actions

**Immediate (Automated):**
1. Scale up if resource constrained:
   ```bash
   kubectl scale deployment/<deployment-name> -n sre-demo --replicas=4
   ```

2. Restart pods if connection pool exhausted:
   ```bash
   kubectl rollout restart deployment/<deployment-name> -n sre-demo
   ```

**Short-term:**
1. Increase resource limits:
   ```bash
   kubectl set resources deployment/<deployment-name> -n sre-demo --limits=cpu=500m,memory=512Mi
   ```

2. Enable HPA if not configured:
   ```bash
   kubectl autoscale deployment/<deployment-name> -n sre-demo --min=2 --max=10 --cpu-percent=70
   ```

**Long-term:**
1. Profile and optimize slow code paths
2. Add caching layer
3. Optimize database queries
4. Implement request queuing/rate limiting

### Escalation Criteria
- P95 latency exceeds 5 seconds
- Latency affects all replicas
- External dependency confirmed as bottleneck
- Business SLA at risk

---

## IRP-006: AKS Node CPU High

**Alert Name:** `aks-node-cpu-high`
**Severity:** 2 (Warning)
**Trigger:** Node CPU usage exceeds 80%

### Detection Query
```kusto
Perf
| where ObjectName == 'K8SNode'
| where CounterName == 'cpuUsagePercentage'
| summarize AvgCPU = avg(CounterValue), MaxCPU = max(CounterValue) by Computer, bin(TimeGenerated, 5m)
| where AvgCPU > 80
| order by TimeGenerated desc
```

### Diagnostic Steps

1. **Identify CPU-heavy pods:**
   ```bash
   kubectl top pods -n sre-demo --sort-by=cpu
   kubectl top pods --all-namespaces --sort-by=cpu | head -20
   ```

2. **Check node utilization:**
   ```bash
   kubectl top nodes
   kubectl describe node <node-name> | grep -A10 "Allocated resources:"
   ```

3. **Review CPU requests vs usage:**
   ```kusto
   Perf
   | where ObjectName == 'K8SContainer'
   | where CounterName == 'cpuUsageNanoCores'
   | summarize AvgCPU = avg(CounterValue) by InstanceName, bin(TimeGenerated, 5m)
   | order by AvgCPU desc
   ```

4. **Check for runaway processes:**
   ```bash
   kubectl exec -it <pod-name> -n sre-demo -- top -b -n 1
   ```

### Mitigation Actions

**Immediate (Automated):**
1. Identify and restart CPU-heavy pods:
   ```bash
   kubectl delete pod <cpu-heavy-pod> -n sre-demo
   ```

2. Scale out cluster if needed:
   ```bash
   az aks scale -g AI -n bfl-sre-aks --node-count 3
   ```

**Short-term:**
1. Set CPU limits on containers:
   ```bash
   kubectl set resources deployment/<deployment-name> -n sre-demo --limits=cpu=500m
   ```

2. Enable cluster autoscaler:
   ```bash
   az aks update -g AI -n bfl-sre-aks --enable-cluster-autoscaler --min-count 2 --max-count 5
   ```

### Escalation Criteria
- Multiple nodes at high CPU
- Autoscaler at max capacity
- Critical services impacted

---

## IRP-007: AKS Node Memory High

**Alert Name:** `aks-node-memory-high`
**Severity:** 2 (Warning)
**Trigger:** Node memory usage exceeds 80%

### Detection Query
```kusto
Perf
| where ObjectName == 'K8SNode'
| where CounterName == 'memoryWorkingSetPercentage'
| summarize AvgMemory = avg(CounterValue), MaxMemory = max(CounterValue) by Computer, bin(TimeGenerated, 5m)
| where AvgMemory > 80
| order by TimeGenerated desc
```

### Diagnostic Steps

1. **Identify memory-heavy pods:**
   ```bash
   kubectl top pods -n sre-demo --sort-by=memory
   kubectl top pods --all-namespaces --sort-by=memory | head -20
   ```

2. **Check node memory allocation:**
   ```bash
   kubectl describe node <node-name> | grep -A5 "Allocated resources:"
   ```

3. **Check for memory leaks:**
   ```kusto
   Perf
   | where ObjectName == 'K8SContainer'
   | where CounterName == 'memoryWorkingSetBytes'
   | summarize AvgMem = avg(CounterValue) by InstanceName, bin(TimeGenerated, 10m)
   | order by TimeGenerated asc
   ```

### Mitigation Actions

**Immediate (Automated):**
1. Restart memory-heavy pods:
   ```bash
   kubectl delete pod <memory-heavy-pod> -n sre-demo
   ```

2. Add nodes if cluster autoscaler not enabled:
   ```bash
   az aks scale -g AI -n bfl-sre-aks --node-count 3
   ```

**Short-term:**
1. Set memory limits:
   ```bash
   kubectl set resources deployment/<deployment-name> -n sre-demo --limits=memory=512Mi
   ```

2. Enable pod eviction based on memory:
   ```yaml
   # Add to kubelet config
   evictionHard:
     memory.available: "100Mi"
   ```

### Escalation Criteria
- Node evicting pods due to memory pressure
- Autoscaler at max capacity
- OOMKills occurring on node

---

## Quick Reference Commands

### Health Checks
```bash
# Overall cluster health
kubectl get nodes
kubectl get pods -n sre-demo
kubectl top nodes
kubectl top pods -n sre-demo

# Check events
kubectl get events -n sre-demo --sort-by='.lastTimestamp'

# Check logs
kubectl logs -n sre-demo -l app=order-service --tail=100
kubectl logs -n sre-demo -l app=inventory-service --tail=100
```

### Common Remediations
```bash
# Restart deployment
kubectl rollout restart deployment/<name> -n sre-demo

# Rollback deployment
kubectl rollout undo deployment/<name> -n sre-demo

# Scale deployment
kubectl scale deployment/<name> -n sre-demo --replicas=3

# Force delete stuck pod
kubectl delete pod <pod-name> -n sre-demo --grace-period=0 --force
```

### Log Analytics Quick Queries
```kusto
# Recent errors
ContainerLog | where _ResourceId contains 'bfl-sre-aks' | where LogEntry contains 'error' | take 50

# Pod status
KubePodInventory | where Namespace == 'sre-demo' | project TimeGenerated, Name, PodStatus, ContainerStatus

# Recent events
KubeEvents | where Namespace == 'sre-demo' | order by TimeGenerated desc | take 50
```
