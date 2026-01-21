// ============================================================================
// Azure SRE Agent Demo - Main Infrastructure Deployment
// For Baja Finserver CTO Presentation
// SRE Agent: bfl-sre | Resource Group: AI
// ============================================================================

targetScope = 'resourceGroup'

// ============================================================================
// Parameters
// ============================================================================

@description('Location for all resources')
param location string = resourceGroup().location

@description('Environment name')
@allowed(['dev', 'demo', 'prod'])
param environment string = 'demo'

@description('Base name for resources')
param baseName string = 'bfl-sre'

@description('AKS cluster name')
param aksClusterName string = '${baseName}-aks'

@description('Log Analytics workspace name')
param logAnalyticsName string = '${baseName}-logs'

@description('Container Registry name')
param acrName string = replace('${baseName}acr', '-', '')

@description('Tags for all resources')
param tags object = {
  environment: environment
  project: 'sre-demo'
  owner: 'baja-finserver'
  purpose: 'cto-demo'
}

// ============================================================================
// Modules
// ============================================================================

// Log Analytics Workspace - Must be deployed first for Container Insights
module logAnalytics 'modules/loganalytics.bicep' = {
  name: 'logAnalytics-deployment'
  params: {
    name: logAnalyticsName
    location: location
    tags: tags
  }
}

// Container Registry for storing application images
module acr 'modules/acr.bicep' = {
  name: 'acr-deployment'
  params: {
    name: acrName
    location: location
    tags: tags
    logAnalyticsWorkspaceId: logAnalytics.outputs.workspaceId
  }
}

// AKS Cluster with Container Insights enabled
module aks 'modules/aks.bicep' = {
  name: 'aks-deployment'
  params: {
    name: aksClusterName
    location: location
    tags: tags
    logAnalyticsWorkspaceId: logAnalytics.outputs.workspaceId
    acrName: acr.outputs.acrName
  }
}

// Alert Rules for SRE Agent
module alerts 'modules/alerts.bicep' = {
  name: 'alerts-deployment'
  params: {
    location: location
    tags: tags
    aksClusterId: aks.outputs.aksClusterId
    aksClusterName: aksClusterName
    logAnalyticsWorkspaceId: logAnalytics.outputs.workspaceId
    actionGroupName: '${baseName}-action-group'
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('AKS cluster name')
output aksClusterName string = aks.outputs.aksClusterName

@description('AKS cluster FQDN')
output aksClusterFqdn string = aks.outputs.aksClusterFqdn

@description('Log Analytics workspace ID')
output logAnalyticsWorkspaceId string = logAnalytics.outputs.workspaceId

@description('Container Registry login server')
output acrLoginServer string = acr.outputs.acrLoginServer

@description('Kubectl connect command')
output kubectlConnectCommand string = 'az aks get-credentials --resource-group ${resourceGroup().name} --name ${aksClusterName}'
