# Azure SRE Agent - Alert to Incident Response Mapping

## Quick Reference: Alerts → Response Plans

| Alert Name | Severity | IRP | Auto-Mitigate | Key Actions |
|------------|----------|-----|---------------|-------------|
| `sre-demo-container-oom-alert` | 🔴 Critical (1) | IRP-001 | ✅ Restart Pod | Memory analysis, increase limits |
| `sre-demo-pod-restart-alert` | 🟡 Warning (2) | IRP-002 | ✅ Check Status | Exit code analysis, rollback |
| `sre-demo-pod-failed-alert` | 🔴 Critical (1) | IRP-003 | ✅ Force Delete | Node check, reschedule |
| `sre-demo-app-error-alert` | 🟡 Warning (2) | IRP-004 | ⚠️ Check Deps | Error pattern analysis |
| `sre-demo-high-response-time` | 🟢 Info (3) | IRP-005 | ✅ Scale Up | Resource analysis |
| `aks-node-cpu-high` | 🟡 Warning (2) | IRP-006 | ⚠️ Review | Scale cluster |
| `aks-node-memory-high` | 🟡 Warning (2) | IRP-007 | ⚠️ Review | Scale cluster |

---

## Detailed Alert → Response Mapping

### 🔴 Critical Alerts (Severity 1)

#### sre-demo-container-oom-alert → IRP-001

**When this fires:**
- Container terminated with reason `OOMKilled`
- Exit code 137 (SIGKILL)

**Agent should check:**
```
1. KubePodInventory → Find terminated containers
2. Perf metrics → Memory trend before OOM
3. Pod spec → Current memory limits
4. ContainerLog → Memory leak indicators
```

**Agent should do:**
```
IMMEDIATE (Auto):
  ✅ Delete/restart the affected pod
  
SHORT-TERM (Approval needed):
  ⚠️ Increase memory limits to 512Mi
  ⚠️ Add memory requests for QoS guarantee
  
LONG-TERM (Manual):
  📋 Profile application memory
  📋 Fix memory leaks in code
  📋 Implement Vertical Pod Autoscaler
```

---

#### sre-demo-pod-failed-alert → IRP-003

**When this fires:**
- Pod status = `Failed` or `Unknown`
- Container status = `Waiting` or `Terminated`

**Agent should check:**
```
1. kubectl get pods → Find failed pods
2. kubectl describe pod → Get failure details
3. KubeEvents → Scheduling/mount failures
4. Node status → Check node health
```

**Agent should do:**
```
IMMEDIATE (Auto):
  ✅ Force delete stuck pods (--grace-period=0)
  ✅ Trigger deployment rollout restart
  
SHORT-TERM (Approval needed):
  ⚠️ Scale cluster if resource constraints
  ⚠️ Cordon/drain problematic nodes
  
LONG-TERM (Manual):
  📋 Add Pod Disruption Budgets
  📋 Configure node auto-repair
  📋 Add anti-affinity for HA
```

---

### 🟡 Warning Alerts (Severity 2)

#### sre-demo-pod-restart-alert → IRP-002

**When this fires:**
- Container restart count > 3
- CrashLoopBackOff status

**Agent should check:**
```
1. KubePodInventory → Restart timeline
2. KubeEvents → BackOff, Failed, Killing events
3. Exit codes → Determine crash reason
4. Previous logs → Error messages before crash
```

**Exit Code Reference:**
| Code | Meaning | Action |
|------|---------|--------|
| 0 | Clean exit | Check liveness probe config |
| 1 | App error | Review application logs |
| 137 | OOM Kill | See IRP-001 |
| 139 | Segfault | Code bug - escalate |
| 143 | SIGTERM | Normal termination |

**Agent should do:**
```
IMMEDIATE (Auto):
  ✅ Check rollout status
  ✅ Describe pod for conditions
  
SHORT-TERM (Approval needed):
  ⚠️ Rollback deployment if recent change
  ⚠️ Increase probe failure threshold
  
LONG-TERM (Manual):
  📋 Implement graceful shutdown
  📋 Add startup probes
  📋 Review probe configurations
```

---

#### sre-demo-app-error-alert → IRP-004

**When this fires:**
- stderr logs contain "error" or "exception"
- Error count > 5 in 15 minutes

**Agent should check:**
```
1. ContainerLog → Error patterns and types
2. Error rate trend → Is it increasing?
3. Service health → Check dependencies
4. Recent deployments → Correlation
```

**Error Pattern Reference:**
| Pattern | Likely Cause | Action |
|---------|--------------|--------|
| `connection refused` | Dependency down | Restart dependency |
| `timeout` | Network/slow dep | Check network |
| `500 error` | App bug | Rollback |
| `NullPointer/TypeError` | Bad data | Check inputs |
| `auth error` | Token expired | Refresh creds |

**Agent should do:**
```
IMMEDIATE (Auto):
  ✅ Check all pod health in namespace
  ✅ Test dependency connectivity
  
SHORT-TERM (Approval needed):
  ⚠️ Rollback if deployment-related
  ⚠️ Restart dependency services
  
LONG-TERM (Manual):
  📋 Implement structured logging
  📋 Add Application Insights
  📋 Implement circuit breakers
```

---

#### aks-node-cpu-high → IRP-006

**When this fires:**
- Node CPU usage > 80% average

**Agent should check:**
```
1. kubectl top pods → Find CPU-heavy pods
2. kubectl top nodes → Overall utilization
3. Allocated resources → Over-commitment check
4. Runaway processes → Check inside pods
```

**Agent should do:**
```
IMMEDIATE (Manual review):
  ⚠️ Identify top CPU consumers
  ⚠️ Consider restarting runaway pods
  
SHORT-TERM (Approval needed):
  ⚠️ Scale cluster to 3+ nodes
  ⚠️ Enable cluster autoscaler
  ⚠️ Set CPU limits on pods
```

---

#### aks-node-memory-high → IRP-007

**When this fires:**
- Node memory usage > 80% average

**Agent should check:**
```
1. kubectl top pods → Find memory-heavy pods
2. Node allocation → Memory commitment
3. Memory pressure → Node conditions
4. Memory trend → Leak detection
```

**Agent should do:**
```
IMMEDIATE (Manual review):
  ⚠️ Identify top memory consumers
  ⚠️ Consider restarting leaky pods
  
SHORT-TERM (Approval needed):
  ⚠️ Scale cluster to 3+ nodes
  ⚠️ Set memory limits on pods
  ⚠️ Enable pod eviction policies
```

---

### 🟢 Informational Alerts (Severity 3)

#### sre-demo-high-response-time → IRP-005

**When this fires:**
- Response times > 1000ms
- Slow request count > 10 in 15 minutes

**Agent should check:**
```
1. ContainerLog → Slow endpoints
2. kubectl top pods → Resource usage
3. CPU throttling → Perf metrics
4. Dependency latency → External calls
```

**Agent should do:**
```
IMMEDIATE (Auto):
  ✅ Scale deployment to 4 replicas (if constrained)
  ✅ Restart pods (if connection pool exhausted)
  
SHORT-TERM (Approval needed):
  ⚠️ Increase CPU/memory limits
  ⚠️ Enable Horizontal Pod Autoscaler
  
LONG-TERM (Manual):
  📋 Profile and optimize code
  📋 Add caching layer
  📋 Optimize database queries
```

---

## Decision Tree for SRE Agent

```
Alert Received
    │
    ├─► Is it CRITICAL (Sev 1)?
    │       │
    │       ├─► OOMKilled? → Restart pod → Analyze memory → Increase limits
    │       │
    │       └─► Pod Failed? → Force delete → Check node → Reschedule
    │
    ├─► Is it WARNING (Sev 2)?
    │       │
    │       ├─► Pod Restarts? → Check exit code → Rollback if needed
    │       │
    │       ├─► App Errors? → Identify pattern → Check dependencies
    │       │
    │       ├─► Node CPU High? → Find heavy pods → Scale cluster
    │       │
    │       └─► Node Memory High? → Find leaky pods → Scale cluster
    │
    └─► Is it INFO (Sev 3)?
            │
            └─► High Latency? → Scale up → Check resources → Optimize
```

---

## Log Analytics Queries for SRE Agent

### Quick Health Check
```kusto
// Overall namespace health
KubePodInventory 
| where Namespace == 'sre-demo' 
| summarize 
    TotalPods = dcount(Name),
    RunningPods = dcountif(Name, PodStatus == 'Running'),
    FailedPods = dcountif(Name, PodStatus in ('Failed', 'Unknown')),
    TotalRestarts = sum(ContainerRestartCount)
| extend HealthScore = (RunningPods * 100) / TotalPods
```

### Recent Issues Summary
```kusto
// Issues in last hour
KubeEvents
| where Namespace == 'sre-demo'
| where TimeGenerated > ago(1h)
| where Type == 'Warning' or Reason in ('OOMKilled', 'BackOff', 'Failed')
| summarize Count = count() by Reason, Name
| order by Count desc
```

### Error Rate
```kusto
// Error rate per service
ContainerLog
| where _ResourceId contains 'bfl-sre-aks'
| where TimeGenerated > ago(1h)
| extend IsError = LogEntry contains 'error' or LogEntry contains 'ERROR'
| summarize 
    TotalLogs = count(),
    ErrorLogs = countif(IsError)
    by ContainerID
| extend ErrorRate = (ErrorLogs * 100.0) / TotalLogs
| where ErrorRate > 0
```

---

## Files Reference

| File | Purpose |
|------|---------|
| [incident-response-plans.md](incident-response-plans.md) | Detailed runbook for each IRP |
| [sre-agent-runbooks.json](sre-agent-runbooks.json) | Machine-readable runbooks for automation |
| [../scenarios/trigger-alerts.ps1](../scenarios/trigger-alerts.ps1) | Script to trigger test alerts |

---

## Demo Script for CTO

1. **Show healthy state:**
   ```powershell
   kubectl get pods -n sre-demo
   ```

2. **Trigger an alert:**
   ```powershell
   cd scenarios
   .\trigger-alerts.ps1 -Scenario oom
   ```

3. **Show alert firing in Azure Portal:**
   - Navigate to Monitor → Alerts
   - Filter by Resource Group: AI

4. **Show SRE Agent detection:**
   - Open Azure SRE Agent (bfl-sre)
   - Show detected issues from Log Analytics
   - Show recommended remediation from runbook

5. **Execute remediation:**
   - Follow IRP steps
   - Show service recovery

6. **Clean up:**
   ```powershell
   .\trigger-alerts.ps1 -Scenario reset
   ```
