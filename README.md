# 🛡️ Self-Healing DevSecOps Cluster

A production-grade, self-healing Kubernetes cluster demonstrating advanced SRE principles including Infrastructure as Code, Zero Trust Security, Observability, and Chaos Engineering.

## 🏗️ Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────────┐
│                         K3d Kubernetes Cluster                          │
│                                                                         │
│  ┌──────────────────────────────────────────────────────────────────┐  │
│  │                    Namespace: monitoring                          │  │
│  │  ┌─────────────┐  ┌─────────────┐  ┌─────────────────────────┐  │  │
│  │  │ Prometheus  │──│ Grafana     │  │ AlertManager            │  │  │
│  │  │  (Metrics)  │  │ (Dashboard) │  │ (Alerting)              │  │  │
│  │  └─────────────┘  └─────────────┘  └─────────────────────────┘  │  │
│  └──────────────────────────────────────────────────────────────────┘  │
│                                │                                        │
│                     Metrics Scraping                                    │
│                                ▼                                        │
│  ┌──────────────────────────────────────────────────────────────────┐  │
│  │                      Namespace: app                               │  │
│  │                                                                   │  │
│  │  ┌─────────────────────┐         ┌─────────────────────┐        │  │
│  │  │   Flask API (x3)    │────────▶│      Redis          │        │  │
│  │  │  ┌───────────────┐  │         │  ┌───────────────┐  │        │  │
│  │  │  │ Liveness Probe│  │         │  │ Liveness Probe│  │        │  │
│  │  │  │ Readiness     │  │         │  │ Persistence   │  │        │  │
│  │  │  │ /metrics      │  │         │  │ /metrics      │  │        │  │
│  │  │  └───────────────┘  │         │  └───────────────┘  │        │  │
│  │  └─────────────────────┘         └─────────────────────┘        │  │
│  │                                                                   │  │
│  │  ┌─────────────────────────────────────────────────────────────┐ │  │
│  │  │              Network Policies (Zero Trust)                   │ │  │
│  │  │  • Default deny all                                          │ │  │
│  │  │  • Flask API → Redis only                                    │ │  │
│  │  │  • Prometheus scraping allowed                               │ │  │
│  │  └─────────────────────────────────────────────────────────────┘ │  │
│  └──────────────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────────┘
```

## 📋 SRE Principles Applied

### 1. Immutable Infrastructure
- **Terraform IaC**: All infrastructure is defined as code in `terraform/`
- **Version Control**: Every change is tracked and reproducible
- **No manual modifications**: Configuration drift is prevented

### 2. Self-Healing Architecture
- **Liveness Probes**: Detect and restart unhealthy containers
- **Readiness Probes**: Prevent traffic to containers not ready to serve
- **Startup Probes**: Allow slow-starting containers time to initialize
- **Pod Disruption Budgets**: Maintain availability during updates

### 3. Security by Design (Zero Trust)
- **Network Policies**: Default deny all, explicit allow rules
- **Pod Security Standards**: Non-root containers, minimal capabilities
- **RBAC**: Least privilege service accounts
- **Image Scanning**: Trivy vulnerability detection

### 4. Observability (Golden Signals)
- **Latency**: Request duration histograms (P50, P95, P99)
- **Traffic**: Request rate per endpoint/method
- **Errors**: 5xx error rates and status code distribution
- **Saturation**: CPU/Memory utilization per pod

### 5. Chaos Engineering
- **Pod Kill Experiments**: Validate self-healing from 50% failure
- **Continuous Chaos**: Ongoing resilience testing
- **Recovery Validation**: Automated SLO verification

## 📁 Project Structure

```
self-healing-devsecops-cluster/
├── terraform/                    # Infrastructure as Code
│   ├── main.tf                  # K3d cluster provisioning
│   ├── variables.tf             # Configurable parameters
│   └── terraform.tfvars.example # Example configuration
│
├── k8s/                          # Kubernetes Manifests
│   ├── base/                    # Core application resources
│   │   ├── namespace.yaml       # Namespace + ResourceQuota + LimitRange
│   │   ├── flask-api-deployment.yaml  # Flask API with probes
│   │   └── redis-deployment.yaml      # Redis with persistence
│   │
│   ├── security/                # Security configurations
│   │   ├── network-policies.yaml     # Zero Trust network rules
│   │   └── pod-security.yaml         # PSS + RBAC + PDBs
│   │
│   └── monitoring/              # Monitoring components
│       └── service-monitors.yaml     # Prometheus targets
│
├── scripts/                      # Automation scripts
│   ├── security_scan.sh         # Trivy vulnerability scanning
│   └── chaos_monkey.py          # Chaos engineering tool
│
├── monitoring/                   # Observability stack
│   ├── install-monitoring.sh    # Helm installation script
│   ├── prometheus-values.yaml   # Prometheus configuration
│   ├── grafana-values.yaml      # Grafana configuration
│   └── dashboards/
│       └── golden-signals.json  # Golden Signals dashboard
│
└── README.md                     # This file
```

## 🚀 Quick Start

### Prerequisites

- Docker Desktop or Docker Engine
- kubectl
- Terraform >= 1.0
- Helm 3.x
- Python 3.8+ (for chaos testing)

### Step 1: Provision the Cluster

```bash
# Navigate to terraform directory
cd terraform

# Initialize Terraform
terraform init

# Review the plan
terraform plan

# Create the cluster
terraform apply -auto-approve

# Configure kubectl
export KUBECONFIG=$(k3d kubeconfig write devsecops-cluster)
```

### Step 2: Deploy the Application

```bash
# Apply namespace and resource controls
kubectl apply -f k8s/base/namespace.yaml

# Deploy Flask API
kubectl apply -f k8s/base/flask-api-deployment.yaml

# Deploy Redis
kubectl apply -f k8s/base/redis-deployment.yaml

# Apply Network Policies
kubectl apply -f k8s/security/network-policies.yaml

# Apply Pod Security
kubectl apply -f k8s/security/pod-security.yaml

# Verify deployments
kubectl get pods -n app -w
```

### Step 3: Install Monitoring Stack

```bash
# Make the script executable
chmod +x monitoring/install-monitoring.sh

# Run the installation
./monitoring/install-monitoring.sh

# Access Grafana
kubectl port-forward -n monitoring svc/grafana 3000:80
# Open http://localhost:3000 (admin/devsecops-admin)
```

### Step 4: Run Security Scan

```bash
# Make the script executable
chmod +x scripts/security_scan.sh

# Run the scan
./scripts/security_scan.sh

# Check reports
ls -la security-reports/
```

### Step 5: Validate Self-Healing

```bash
# Install Python dependencies
pip install kubernetes

# Run the validation test
python scripts/chaos_monkey.py validate -n app -l "app=flask-api"

# Expected output:
# ✅ PASSED: Cluster self-healing validated!
#    Recovery time: 15.3s (SLO: 60s)
```

## 🔧 Configuration Options

### Terraform Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `cluster_name` | `devsecops-cluster` | K3d cluster name |
| `server_count` | `1` | Control plane nodes |
| `agent_count` | `2` | Worker nodes |
| `environment` | `dev` | Environment label |
| `grafana_port` | `3000` | Grafana access port |
| `prometheus_port` | `9090` | Prometheus access port |

### Resource Quotas

The `app` namespace has the following limits:

| Resource | Request | Limit |
|----------|---------|-------|
| CPU | 2 cores | 4 cores |
| Memory | 2Gi | 4Gi |
| Pods | - | 20 |

## 📊 Observability

### Golden Signals Dashboard

The Grafana dashboard includes:

1. **Service Health Overview**
   - Pod readiness indicators
   - Success rate SLI
   - P95 latency gauge

2. **Latency Section**
   - Request latency percentiles (P50, P95, P99)
   - Latency by endpoint
   - Latency distribution histogram

3. **Traffic Section**
   - Request rate by endpoint (RPS)
   - Request rate by HTTP method
   - Total throughput

4. **Errors Section**
   - 5xx error rate
   - Requests by status code
   - Error budget consumption

5. **Saturation Section**
   - Memory utilization by pod
   - CPU utilization by pod
   - Redis memory usage

### Accessing Metrics

```bash
# Prometheus
kubectl port-forward -n monitoring svc/prometheus-server 9090:80

# Grafana
kubectl port-forward -n monitoring svc/grafana 3000:80

# Flask API metrics
kubectl port-forward -n app svc/flask-api 5000:5000
curl http://localhost:5000/metrics
```

## 🔒 Security Features

### Network Policies

```yaml
# Default: Deny all traffic
# Allowed flows:
Flask API ← Prometheus (metrics scraping)
Flask API → Redis (port 6379)
Flask API ← External (port 5000)
Redis     ← Flask API only
Redis     ← Prometheus (metrics scraping)
```

### Pod Security

- **runAsNonRoot**: true
- **allowPrivilegeEscalation**: false
- **readOnlyRootFilesystem**: true (where possible)
- **capabilities**: DROP ALL

### Image Scanning

The `security_scan.sh` script scans:
- All container images for CVEs
- Kubernetes manifests for misconfigurations
- Filesystem for exposed secrets

## 🐒 Chaos Engineering

### Available Experiments

```bash
# Kill random pods (50%)
python scripts/chaos_monkey.py kill -n app

# Continuous chaos for 5 minutes
python scripts/chaos_monkey.py continuous -d 300

# Validate self-healing
python scripts/chaos_monkey.py validate

# Check current status
python scripts/chaos_monkey.py status
```

### Recovery Validation

The cluster must:
- ✅ Recover from 50% pod failure
- ✅ Recovery time < 60 seconds (SLO)
- ✅ No manual intervention required

## 🧪 Testing the System

### Health Checks

```bash
# Liveness check
curl http://localhost:5000/health/live

# Readiness check
curl http://localhost:5000/health/ready

# System metrics
curl http://localhost:5000/api/v1/system
```

### Load Testing

```bash
# Generate traffic
for i in {1..100}; do
  curl -s http://localhost:5000/api/v1/system > /dev/null &
done
```

### Failure Injection

```bash
# Kill a pod manually
kubectl delete pod -n app -l app=flask-api --wait=false

# Watch recovery
kubectl get pods -n app -w
```

## 📈 Service Level Objectives (SLOs)

| SLO | Target | Measured By |
|-----|--------|-------------|
| Availability | 99.9% | Success rate of requests |
| Latency (P95) | < 200ms | Response time histogram |
| Error Rate | < 0.1% | 5xx responses / total |
| Recovery Time | < 60s | Time to full recovery |

## 🛠️ Troubleshooting

### Common Issues

**Pods not starting:**
```bash
kubectl describe pod -n app <pod-name>
kubectl logs -n app <pod-name>
```

**Network policies blocking:**
```bash
kubectl get networkpolicies -n app
kubectl describe networkpolicy -n app <policy-name>
```

**Resource quota exceeded:**
```bash
kubectl describe resourcequota -n app
kubectl top pods -n app
```

## 📚 References

- [SRE Book - Google](https://sre.google/sre-book/table-of-contents/)
- [Kubernetes Documentation](https://kubernetes.io/docs/)
- [Prometheus Best Practices](https://prometheus.io/docs/practices/)
- [Chaos Engineering Principles](https://principlesofchaos.org/)
- [Trivy Documentation](https://aquasecurity.github.io/trivy/)

## 🎓 Learning Outcomes

This project demonstrates proficiency in:

1. **Infrastructure as Code** - Terraform for reproducible infrastructure
2. **Container Orchestration** - Kubernetes deployments, services, and policies
3. **Observability** - Prometheus + Grafana for Golden Signals monitoring
4. **Security** - Network policies, PSS, RBAC, and vulnerability scanning
5. **Chaos Engineering** - Automated resilience testing and validation
6. **SRE Practices** - SLOs, error budgets, and toil reduction

---

**Author**: Final Year CS Student - Systems & Reliability Specialization  
**License**: MIT  
**Version**: 1.0.0
