// ============================================================================
// Log Analytics Workspace Module
// Enables Container Insights and Prometheus metrics collection
// ============================================================================

@description('Name of the Log Analytics workspace')
param name string

@description('Location for the workspace')
param location string

@description('Tags for the resource')
param tags object = {}

@description('Retention period in days')
param retentionInDays int = 30

// ============================================================================
// Log Analytics Workspace
// ============================================================================

resource logAnalyticsWorkspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: retentionInDays
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
    }
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

// Container Insights Solution
resource containerInsightsSolution 'Microsoft.OperationsManagement/solutions@2015-11-01-preview' = {
  name: 'ContainerInsights(${logAnalyticsWorkspace.name})'
  location: location
  tags: tags
  plan: {
    name: 'ContainerInsights(${logAnalyticsWorkspace.name})'
    publisher: 'Microsoft'
    product: 'OMSGallery/ContainerInsights'
    promotionCode: ''
  }
  properties: {
    workspaceResourceId: logAnalyticsWorkspace.id
  }
}

// ============================================================================
// Saved Searches for SRE Demo Scenarios
// ============================================================================

// Query: Application Memory Pressure
resource savedSearchMemoryPressure 'Microsoft.OperationalInsights/workspaces/savedSearches@2020-08-01' = {
  parent: logAnalyticsWorkspace
  name: 'SRE-AppMemoryPressure'
  properties: {
    category: 'SRE-Demo'
    displayName: 'Application Memory Pressure Detection'
    query: '''
      Perf
      | where ObjectName == "K8SContainer" and CounterName == "memoryWorkingSetBytes"
      | summarize AvgMemory = avg(CounterValue) by bin(TimeGenerated, 1m), InstanceName
      | where AvgMemory > 1073741824
      | order by TimeGenerated desc
    '''
    version: 2
  }
}

// Query: Pod Crash Loops
resource savedSearchCrashLoops 'Microsoft.OperationalInsights/workspaces/savedSearches@2020-08-01' = {
  parent: logAnalyticsWorkspace
  name: 'SRE-PodCrashLoops'
  properties: {
    category: 'SRE-Demo'
    displayName: 'Pod Crash Loop Detection'
    query: '''
      KubePodInventory
      | where PodStatus == "Failed" or PodStatus == "Unknown"
      | summarize RestartCount = count() by PodName, Namespace, bin(TimeGenerated, 5m)
      | where RestartCount > 3
      | order by RestartCount desc
    '''
    version: 2
  }
}

// Query: Node Not Ready
resource savedSearchNodeNotReady 'Microsoft.OperationalInsights/workspaces/savedSearches@2020-08-01' = {
  parent: logAnalyticsWorkspace
  name: 'SRE-NodeNotReady'
  properties: {
    category: 'SRE-Demo'
    displayName: 'Node Not Ready Status'
    query: '''
      KubeNodeInventory
      | where Status != "Ready"
      | summarize by Computer, Status, TimeGenerated
      | order by TimeGenerated desc
    '''
    version: 2
  }
}

// Query: High CPU Containers
resource savedSearchHighCPU 'Microsoft.OperationalInsights/workspaces/savedSearches@2020-08-01' = {
  parent: logAnalyticsWorkspace
  name: 'SRE-HighCPUContainers'
  properties: {
    category: 'SRE-Demo'
    displayName: 'High CPU Usage Containers'
    query: '''
      Perf
      | where ObjectName == "K8SContainer" and CounterName == "cpuUsageNanoCores"
      | summarize AvgCPU = avg(CounterValue) by bin(TimeGenerated, 1m), InstanceName
      | where AvgCPU > 900000000
      | order by TimeGenerated desc
    '''
    version: 2
  }
}

// Query: Application Error Logs
resource savedSearchAppErrors 'Microsoft.OperationalInsights/workspaces/savedSearches@2020-08-01' = {
  parent: logAnalyticsWorkspace
  name: 'SRE-ApplicationErrors'
  properties: {
    category: 'SRE-Demo'
    displayName: 'Application Error Logs'
    query: '''
      ContainerLog
      | where LogEntrySource == "stderr"
      | where LogEntry contains "error" or LogEntry contains "exception" or LogEntry contains "failed"
      | project TimeGenerated, ContainerID, LogEntry
      | order by TimeGenerated desc
      | take 100
    '''
    version: 2
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('Log Analytics workspace ID')
output workspaceId string = logAnalyticsWorkspace.id

@description('Log Analytics workspace name')
output workspaceName string = logAnalyticsWorkspace.name

@description('Log Analytics workspace customer ID (for agents)')
output workspaceCustomerId string = logAnalyticsWorkspace.properties.customerId
