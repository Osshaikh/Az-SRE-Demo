// ============================================================================
// AKS Cluster Module
// Configured with Container Insights and Prometheus metrics for SRE monitoring
// ============================================================================

@description('Name of the AKS cluster')
param name string

@description('Location for the cluster')
param location string

@description('Tags for the resource')
param tags object = {}

@description('Log Analytics workspace ID for Container Insights')
param logAnalyticsWorkspaceId string

@description('ACR name for image pull access')
param acrName string

@description('Kubernetes version')
param kubernetesVersion string = '1.33'

@description('System node pool VM size')
param systemNodeVmSize string = 'Standard_DS2_v2'

@description('System node pool count')
param systemNodeCount int = 2

@description('User node pool VM size')
param userNodeVmSize string = 'Standard_DS2_v2'

@description('User node pool min count (for autoscaling)')
param userNodeMinCount int = 1

@description('User node pool max count (for autoscaling)')
param userNodeMaxCount int = 5

// ============================================================================
// AKS Cluster
// ============================================================================

resource aksCluster 'Microsoft.ContainerService/managedClusters@2024-02-01' = {
  name: name
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  sku: {
    name: 'Base'
    tier: 'Standard'
  }
  properties: {
    dnsPrefix: '${name}-dns'
    kubernetesVersion: kubernetesVersion
    enableRBAC: true
    
    // Network configuration
    networkProfile: {
      networkPlugin: 'azure'
      networkPolicy: 'azure'
      loadBalancerSku: 'standard'
      serviceCidr: '10.0.0.0/16'
      dnsServiceIP: '10.0.0.10'
    }
    
    // System node pool
    agentPoolProfiles: [
      {
        name: 'systempool'
        count: systemNodeCount
        vmSize: systemNodeVmSize
        mode: 'System'
        osType: 'Linux'
        osSKU: 'Ubuntu'
        enableAutoScaling: false
        availabilityZones: ['1', '3']
        nodeTaints: ['CriticalAddonsOnly=true:NoSchedule']
        nodeLabels: {
          'nodepool-type': 'system'
          'environment': 'demo'
        }
      }
      {
        name: 'userpool'
        count: 2
        minCount: userNodeMinCount
        maxCount: userNodeMaxCount
        vmSize: userNodeVmSize
        mode: 'User'
        osType: 'Linux'
        osSKU: 'Ubuntu'
        enableAutoScaling: true
        availabilityZones: ['1', '3']
        nodeLabels: {
          'nodepool-type': 'user'
          'environment': 'demo'
          'workload': 'sre-demo-apps'
        }
      }
    ]
    
    // Add-ons for monitoring
    addonProfiles: {
      // Container Insights (OMS Agent)
      omsagent: {
        enabled: true
        config: {
          logAnalyticsWorkspaceResourceID: logAnalyticsWorkspaceId
          useAADAuth: 'true'
        }
      }
      // Azure Policy for Kubernetes
      azurepolicy: {
        enabled: true
        config: {
          version: 'v2'
        }
      }
    }
    
    // Azure Monitor metrics
    azureMonitorProfile: {
      metrics: {
        enabled: true
        kubeStateMetrics: {
          metricLabelsAllowlist: '*'
          metricAnnotationsAllowList: '*'
        }
      }
    }
    
    // Auto-upgrade channel
    autoUpgradeProfile: {
      upgradeChannel: 'stable'
    }
    
    // Defender for containers
    securityProfile: {
      defender: {
        securityMonitoring: {
          enabled: true
        }
        logAnalyticsWorkspaceResourceId: logAnalyticsWorkspaceId
      }
    }
  }
}

// Reference existing ACR
resource acr 'Microsoft.ContainerRegistry/registries@2023-01-01-preview' existing = {
  name: acrName
}

// Role assignment for AKS to pull from ACR
resource acrPullRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(aksCluster.id, acr.id, 'acrpull')
  scope: acr
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7f951dda-4ed3-4680-a7ca-43fe172d538d') // AcrPull role
    principalId: aksCluster.properties.identityProfile.kubeletidentity.objectId
    principalType: 'ServicePrincipal'
  }
}

// Diagnostic settings to send AKS logs to Log Analytics
resource aksDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: '${name}-diagnostics'
  scope: aksCluster
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: [
      {
        category: 'kube-apiserver'
        enabled: true
        retentionPolicy: {
          enabled: true
          days: 30
        }
      }
      {
        category: 'kube-audit'
        enabled: true
        retentionPolicy: {
          enabled: true
          days: 30
        }
      }
      {
        category: 'kube-audit-admin'
        enabled: true
        retentionPolicy: {
          enabled: true
          days: 30
        }
      }
      {
        category: 'kube-controller-manager'
        enabled: true
        retentionPolicy: {
          enabled: true
          days: 30
        }
      }
      {
        category: 'kube-scheduler'
        enabled: true
        retentionPolicy: {
          enabled: true
          days: 30
        }
      }
      {
        category: 'cluster-autoscaler'
        enabled: true
        retentionPolicy: {
          enabled: true
          days: 30
        }
      }
      {
        category: 'guard'
        enabled: true
        retentionPolicy: {
          enabled: true
          days: 30
        }
      }
    ]
    metrics: [
      {
        category: 'AllMetrics'
        enabled: true
        retentionPolicy: {
          enabled: true
          days: 30
        }
      }
    ]
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('AKS cluster resource ID')
output aksClusterId string = aksCluster.id

@description('AKS cluster name')
output aksClusterName string = aksCluster.name

@description('AKS cluster FQDN')
output aksClusterFqdn string = aksCluster.properties.fqdn

@description('AKS kubelet identity object ID')
output kubeletIdentityObjectId string = aksCluster.properties.identityProfile.kubeletidentity.objectId

@description('AKS cluster managed identity principal ID')
output clusterIdentityPrincipalId string = aksCluster.identity.principalId
