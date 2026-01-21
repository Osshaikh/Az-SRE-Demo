// ============================================================================
// Alert Rules Module for SRE Agent (bfl-sre)
// Configures alerts that the SRE Agent will monitor and respond to
// ============================================================================

@description('Location for alerts')
param location string

@description('Tags for resources')
param tags object = {}

@description('AKS cluster resource ID')
param aksClusterId string

@description('AKS cluster name')
param aksClusterName string

@description('Log Analytics workspace ID')
param logAnalyticsWorkspaceId string

@description('Action group name for alert notifications')
param actionGroupName string

// ============================================================================
// Action Group for SRE Agent Notifications
// ============================================================================

resource actionGroup 'Microsoft.Insights/actionGroups@2023-01-01' = {
  name: actionGroupName
  location: 'global'
  tags: tags
  properties: {
    groupShortName: 'bfl-sre-ag'
    enabled: true
    // Email for CTO Demo notifications
    emailReceivers: [
      {
        name: 'SRE-Team-Email'
        emailAddress: 'sre-alerts@baja-finserver.com'
        useCommonAlertSchema: true
      }
    ]
    // Webhook for automation (SRE Agent integration)
    webhookReceivers: [
      {
        name: 'SRE-Agent-Webhook'
        serviceUri: 'https://bfl-sre-agent.azurewebsites.net/api/alerts'
        useCommonAlertSchema: true
        useAadAuth: true
      }
    ]
  }
}

// ============================================================================
// Application-Level Alert Rules
// ============================================================================

// Alert: High Memory Usage in Containers
resource alertHighMemory 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'SRE-Alert-HighMemoryUsage'
  location: location
  tags: union(tags, { 'sre-category': 'application', 'sre-severity': 'warning' })
  properties: {
    displayName: 'SRE: High Memory Usage in Containers'
    description: 'Alert when container memory usage exceeds 85% of limit. SRE Agent should diagnose memory pressure and recommend pod restart or scaling.'
    severity: 2
    enabled: true
    evaluationFrequency: 'PT1M'
    scopes: [logAnalyticsWorkspaceId]
    windowSize: 'PT5M'
    criteria: {
      allOf: [
        {
          query: '''
            Perf
            | where ObjectName == "K8SContainer" and CounterName == "memoryWorkingSetBytes"
            | summarize AvgMemory = avg(CounterValue) by bin(TimeGenerated, 1m), InstanceName, _ResourceId
            | where AvgMemory > 900000000
            | project TimeGenerated, InstanceName, MemoryMB = AvgMemory / 1048576
          '''
          timeAggregation: 'Count'
          dimensions: []
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            minFailingPeriodsToAlert: 3
            numberOfEvaluationPeriods: 5
          }
        }
      ]
    }
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        'sre-action': 'diagnose-memory'
        'remediation-hint': 'Check for memory leaks, consider pod restart or HPA scaling'
      }
    }
  }
}

// Alert: High CPU Usage in Containers
resource alertHighCPU 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'SRE-Alert-HighCPUUsage'
  location: location
  tags: union(tags, { 'sre-category': 'application', 'sre-severity': 'warning' })
  properties: {
    displayName: 'SRE: High CPU Usage in Containers'
    description: 'Alert when container CPU usage exceeds 90%. SRE Agent should analyze CPU patterns and recommend scaling or throttling adjustments.'
    severity: 2
    enabled: true
    evaluationFrequency: 'PT1M'
    scopes: [logAnalyticsWorkspaceId]
    windowSize: 'PT5M'
    criteria: {
      allOf: [
        {
          query: '''
            Perf
            | where ObjectName == "K8SContainer" and CounterName == "cpuUsageNanoCores"
            | summarize AvgCPU = avg(CounterValue) by bin(TimeGenerated, 1m), InstanceName
            | where AvgCPU > 900000000
            | project TimeGenerated, InstanceName, CPUPercent = AvgCPU / 1000000000 * 100
          '''
          timeAggregation: 'Count'
          dimensions: []
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            minFailingPeriodsToAlert: 3
            numberOfEvaluationPeriods: 5
          }
        }
      ]
    }
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        'sre-action': 'diagnose-cpu'
        'remediation-hint': 'Check for CPU-intensive operations, consider HPA or resource limit adjustments'
      }
    }
  }
}

// Alert: Pod Crash Loops
resource alertCrashLoop 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'SRE-Alert-PodCrashLoop'
  location: location
  tags: union(tags, { 'sre-category': 'application', 'sre-severity': 'critical' })
  properties: {
    displayName: 'SRE: Pod Crash Loop Detected'
    description: 'Alert when pods restart more than 3 times in 5 minutes. SRE Agent should analyze logs and identify root cause.'
    severity: 1
    enabled: true
    evaluationFrequency: 'PT1M'
    scopes: [logAnalyticsWorkspaceId]
    windowSize: 'PT5M'
    criteria: {
      allOf: [
        {
          query: '''
            KubePodInventory
            | where PodStatus == "Failed" or PodStatus == "Unknown"
            | summarize RestartCount = count() by PodName, Namespace, ClusterName
            | where RestartCount > 3
            | project PodName, Namespace, RestartCount
          '''
          timeAggregation: 'Count'
          dimensions: []
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            minFailingPeriodsToAlert: 1
            numberOfEvaluationPeriods: 1
          }
        }
      ]
    }
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        'sre-action': 'analyze-crashloop'
        'remediation-hint': 'Check container logs, verify image, check resource limits and liveness probes'
      }
    }
  }
}

// Alert: Application Errors in Logs
resource alertAppErrors 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'SRE-Alert-ApplicationErrors'
  location: location
  tags: union(tags, { 'sre-category': 'application', 'sre-severity': 'warning' })
  properties: {
    displayName: 'SRE: Application Errors Detected'
    description: 'Alert when application error rate exceeds threshold. SRE Agent should analyze error patterns.'
    severity: 2
    enabled: true
    evaluationFrequency: 'PT1M'
    scopes: [logAnalyticsWorkspaceId]
    windowSize: 'PT5M'
    criteria: {
      allOf: [
        {
          query: '''
            ContainerLog
            | where LogEntrySource == "stderr"
            | where LogEntry contains "error" or LogEntry contains "exception" or LogEntry contains "fatal"
            | summarize ErrorCount = count() by bin(TimeGenerated, 5m), ContainerID
            | where ErrorCount > 10
          '''
          timeAggregation: 'Count'
          dimensions: []
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            minFailingPeriodsToAlert: 2
            numberOfEvaluationPeriods: 3
          }
        }
      ]
    }
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        'sre-action': 'analyze-errors'
        'remediation-hint': 'Check application logs, trace error patterns, check dependencies'
      }
    }
  }
}

// ============================================================================
// Cluster-Level Alert Rules
// ============================================================================

// Alert: Node Not Ready
resource alertNodeNotReady 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'SRE-Alert-NodeNotReady'
  location: location
  tags: union(tags, { 'sre-category': 'cluster', 'sre-severity': 'critical' })
  properties: {
    displayName: 'SRE: Cluster Node Not Ready'
    description: 'Alert when a node enters NotReady state. SRE Agent should diagnose node health and recommend remediation.'
    severity: 1
    enabled: true
    evaluationFrequency: 'PT1M'
    scopes: [logAnalyticsWorkspaceId]
    windowSize: 'PT5M'
    criteria: {
      allOf: [
        {
          query: '''
            KubeNodeInventory
            | where Status != "Ready"
            | summarize by Computer, Status, Labels
            | project NodeName = Computer, Status, Labels
          '''
          timeAggregation: 'Count'
          dimensions: []
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            minFailingPeriodsToAlert: 2
            numberOfEvaluationPeriods: 3
          }
        }
      ]
    }
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        'sre-action': 'diagnose-node'
        'remediation-hint': 'Check node conditions, kubelet status, consider node drain and replacement'
      }
    }
  }
}

// Alert: Disk Pressure on Nodes
resource alertDiskPressure 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'SRE-Alert-DiskPressure'
  location: location
  tags: union(tags, { 'sre-category': 'cluster', 'sre-severity': 'warning' })
  properties: {
    displayName: 'SRE: Node Disk Pressure'
    description: 'Alert when node disk usage exceeds 85%. SRE Agent should identify disk consumers and recommend cleanup.'
    severity: 2
    enabled: true
    evaluationFrequency: 'PT5M'
    scopes: [logAnalyticsWorkspaceId]
    windowSize: 'PT15M'
    criteria: {
      allOf: [
        {
          query: '''
            Perf
            | where ObjectName == "LogicalDisk" and CounterName == "% Used Space"
            | summarize AvgDiskUsed = avg(CounterValue) by Computer, InstanceName
            | where AvgDiskUsed > 85
            | project NodeName = Computer, DiskUsedPercent = AvgDiskUsed
          '''
          timeAggregation: 'Count'
          dimensions: []
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            minFailingPeriodsToAlert: 2
            numberOfEvaluationPeriods: 3
          }
        }
      ]
    }
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        'sre-action': 'diagnose-disk'
        'remediation-hint': 'Identify large files/logs, clean up unused images, check PVC usage'
      }
    }
  }
}

// Alert: Pending Pods (Scheduling Issues)
resource alertPendingPods 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'SRE-Alert-PendingPods'
  location: location
  tags: union(tags, { 'sre-category': 'cluster', 'sre-severity': 'warning' })
  properties: {
    displayName: 'SRE: Pods Pending - Scheduling Issues'
    description: 'Alert when pods are stuck in Pending state. SRE Agent should analyze scheduling constraints.'
    severity: 2
    enabled: true
    evaluationFrequency: 'PT1M'
    scopes: [logAnalyticsWorkspaceId]
    windowSize: 'PT10M'
    criteria: {
      allOf: [
        {
          query: '''
            KubePodInventory
            | where PodStatus == "Pending"
            | summarize PendingCount = count() by Namespace, ClusterName
            | where PendingCount > 2
            | project Namespace, PendingCount
          '''
          timeAggregation: 'Count'
          dimensions: []
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            minFailingPeriodsToAlert: 3
            numberOfEvaluationPeriods: 5
          }
        }
      ]
    }
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        'sre-action': 'diagnose-scheduling'
        'remediation-hint': 'Check resource requests, node selector, taints/tolerations, cluster autoscaler'
      }
    }
  }
}

// Alert: OOM Killed Containers
resource alertOOMKilled 'Microsoft.Insights/scheduledQueryRules@2023-03-15-preview' = {
  name: 'SRE-Alert-OOMKilled'
  location: location
  tags: union(tags, { 'sre-category': 'cluster', 'sre-severity': 'critical' })
  properties: {
    displayName: 'SRE: Container OOM Killed'
    description: 'Alert when containers are OOM killed. SRE Agent should analyze memory patterns and adjust limits.'
    severity: 1
    enabled: true
    evaluationFrequency: 'PT1M'
    scopes: [logAnalyticsWorkspaceId]
    windowSize: 'PT5M'
    criteria: {
      allOf: [
        {
          query: '''
            KubeEvents
            | where Reason == "OOMKilled" or Message contains "OOMKilled"
            | summarize OOMCount = count() by ObjectKind, Name, Namespace
            | project Kind = ObjectKind, Name, Namespace, OOMCount
          '''
          timeAggregation: 'Count'
          dimensions: []
          operator: 'GreaterThan'
          threshold: 0
          failingPeriods: {
            minFailingPeriodsToAlert: 1
            numberOfEvaluationPeriods: 1
          }
        }
      ]
    }
    actions: {
      actionGroups: [actionGroup.id]
      customProperties: {
        'sre-action': 'diagnose-oom'
        'remediation-hint': 'Increase memory limits, check for memory leaks, optimize application memory usage'
      }
    }
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('Action group resource ID')
output actionGroupId string = actionGroup.id

@description('List of alert rule names')
output alertRuleNames array = [
  alertHighMemory.name
  alertHighCPU.name
  alertCrashLoop.name
  alertAppErrors.name
  alertNodeNotReady.name
  alertDiskPressure.name
  alertPendingPods.name
  alertOOMKilled.name
]
