# Azure SRE Agent Demo - Baja Finserver CTO Presentation

## Overview
This demo showcases the Azure SRE Agent (`bfl-sre`) capabilities for automated incident detection, diagnosis, and remediation on AKS workloads.

## Architecture

```
┌──────────────────────────────────────────────────────────────────┐
│                        Azure SRE Agent (bfl-sre)                  │
│              Resource Group: AI                                   │
├──────────────────────────────────────────────────────────────────┤
│                           Monitors                                │
│     ┌─────────────────────────────────────────────────────┐      │
│     │              Azure Monitor Log Analytics             │      │
│     │         (Container Insights + Prometheus)            │      │
│     └─────────────────────────────────────────────────────┘      │
│                              ▲                                    │
│          ┌───────────────────┼───────────────────┐               │
│          │                   │                   │               │
│     App Logs            Node Metrics      Cluster Events         │
│          │                   │                   │               │
├──────────┴───────────────────┴───────────────────┴───────────────┤
│                    Azure Kubernetes Service (AKS)                 │
│  ┌─────────────────┐              ┌─────────────────┐            │
│  │  Order Service  │◄────────────►│Inventory Service│            │
│  │   (Node.js)     │              │   (Python)      │            │
│  └─────────────────┘              └─────────────────┘            │
│                                                                   │
│  Built-in Failure Scenarios:                                     │
│  • Memory leaks       • CPU spikes                               │
│  • Dependency timeouts • Network partitions                      │
│  • Crash loops        • Resource exhaustion                      │
└──────────────────────────────────────────────────────────────────┘
```

## Demo Scenarios

### Scenario 1: Application-Level Failures
| Failure Type | Trigger | Expected SRE Response |
|--------------|---------|----------------------|
| Memory Leak | `POST /order-service/chaos/memory-leak` | Alert → Diagnose → Recommend pod restart |
| High CPU | `POST /order-service/chaos/cpu-spike` | Alert → Throttling analysis → Scaling recommendation |
| Dependency Timeout | `POST /order-service/chaos/timeout` | Alert → Trace analysis → Circuit breaker suggestion |
| Crash Loop | Kill pod repeatedly | Alert → Log analysis → Root cause identification |

### Scenario 2: Cluster-Level Failures
| Failure Type | Trigger | Expected SRE Response |
|--------------|---------|----------------------|
| Node Not Ready | Cordon & drain node | Alert → Node health check → Remediation |
| Resource Exhaustion | Deploy resource-hungry pods | Alert → Resource analysis → Autoscaling |
| Network Issues | Apply network policy | Alert → Connectivity diagnosis → Policy correction |
| Disk Pressure | Fill persistent volume | Alert → Storage analysis → Cleanup recommendation |

## Quick Start

```bash
# 1. Deploy infrastructure
cd deploy
./deploy.ps1 -ResourceGroup "AI" -Location "eastus"

# 2. Deploy sample applications
kubectl apply -f apps/order-service/k8s/
kubectl apply -f apps/inventory-service/k8s/

# 3. Verify SRE Agent alerts are configured
az monitor alert list -g AI

# 4. Trigger a failure scenario
./scenarios/app-failure.ps1 -Scenario "memory-leak"
```

## Folder Structure

```
SRE-Demo/
├── infra/                    # Bicep infrastructure templates
│   ├── main.bicep           # Main deployment orchestration
│   ├── modules/
│   │   ├── aks.bicep        # AKS cluster with monitoring
│   │   ├── loganalytics.bicep # Log Analytics workspace
│   │   ├── acr.bicep        # Container Registry
│   │   └── alerts.bicep     # Alert rules for SRE
│   └── parameters/
│       └── main.parameters.json
├── apps/
│   ├── order-service/       # Node.js order processing app
│   │   ├── src/
│   │   ├── Dockerfile
│   │   └── k8s/
│   └── inventory-service/   # Python inventory management app
│       ├── src/
│       ├── Dockerfile
│       └── k8s/
├── scenarios/               # Failure injection scripts
│   ├── app-failure.ps1
│   └── cluster-failure.ps1
├── deploy/
│   └── deploy.ps1          # End-to-end deployment
└── docs/
    └── demo-runbook.md     # CTO presentation guide
```

## Prerequisites

- Azure Subscription with Contributor access
- Azure CLI (`az`) installed
- kubectl configured
- PowerShell 7+

## SRE Agent Configuration

The `bfl-sre` agent in resource group `AI` is configured with:
- **Alert Rules**: CPU, Memory, Pod failures, Node status
- **Action Groups**: Auto-remediation and notification
- **Workbooks**: Real-time dashboards for the demo
