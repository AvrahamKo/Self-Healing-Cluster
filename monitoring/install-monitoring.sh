#!/bin/bash
# =============================================================================
# Monitoring Stack Installation Script
# =============================================================================
# Deploys Prometheus and Grafana using Helm with custom configurations
# optimized for the DevSecOps cluster.
# =============================================================================

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MONITORING_DIR="${SCRIPT_DIR}/../monitoring"

print_header() {
    echo -e "\n${BLUE}=============================================================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}=============================================================================${NC}\n"
}

print_success() {
    echo -e "${GREEN}✓ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}⚠ $1${NC}"
}

print_error() {
    echo -e "${RED}✗ $1${NC}"
}

# =============================================================================
# Prerequisites Check
# =============================================================================

check_prerequisites() {
    print_header "Checking Prerequisites"
    
    # Check kubectl
    if ! command -v kubectl &> /dev/null; then
        print_error "kubectl not found. Please install kubectl."
        exit 1
    fi
    print_success "kubectl found"
    
    # Check helm
    if ! command -v helm &> /dev/null; then
        print_warning "Helm not found. Installing..."
        curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
    fi
    print_success "Helm version: $(helm version --short)"
    
    # Check cluster connection
    if ! kubectl cluster-info &> /dev/null; then
        print_error "Cannot connect to Kubernetes cluster"
        exit 1
    fi
    print_success "Connected to Kubernetes cluster"
}

# =============================================================================
# Namespace Setup
# =============================================================================

setup_namespace() {
    print_header "Setting up Monitoring Namespace"
    
    kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
    kubectl label namespace monitoring name=monitoring --overwrite
    print_success "Monitoring namespace ready"
}

# =============================================================================
# Add Helm Repositories
# =============================================================================

add_helm_repos() {
    print_header "Adding Helm Repositories"
    
    helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
    helm repo add grafana https://grafana.github.io/helm-charts
    helm repo update
    
    print_success "Helm repositories updated"
}

# =============================================================================
# Install Prometheus
# =============================================================================

install_prometheus() {
    print_header "Installing Prometheus"
    
    # Create Prometheus values file
    cat > "${MONITORING_DIR}/prometheus-values.yaml" << 'EOF'
# Prometheus Helm Values for DevSecOps Cluster

server:
  # Enable persistent storage
  persistentVolume:
    enabled: true
    size: 8Gi
  
  # Resource limits
  resources:
    requests:
      cpu: 200m
      memory: 512Mi
    limits:
      cpu: 1000m
      memory: 1Gi
  
  # Service configuration
  service:
    type: NodePort
    nodePort: 30090
  
  # Retention settings
  retention: "7d"
  
  # Global scrape configuration
  global:
    scrape_interval: 15s
    evaluation_interval: 15s

# AlertManager
alertmanager:
  enabled: true
  persistentVolume:
    enabled: true
    size: 2Gi
  
  resources:
    requests:
      cpu: 50m
      memory: 64Mi
    limits:
      cpu: 200m
      memory: 256Mi

# Node Exporter for host metrics
nodeExporter:
  enabled: true
  resources:
    requests:
      cpu: 50m
      memory: 32Mi
    limits:
      cpu: 100m
      memory: 64Mi

# Push Gateway
pushgateway:
  enabled: false

# Kube State Metrics
kubeStateMetrics:
  enabled: true

# Additional scrape configs for our application
serverFiles:
  prometheus.yml:
    scrape_configs:
      - job_name: 'kubernetes-pods'
        kubernetes_sd_configs:
          - role: pod
        relabel_configs:
          - source_labels: [__meta_kubernetes_pod_annotation_prometheus_io_scrape]
            action: keep
            regex: true
          - source_labels: [__meta_kubernetes_pod_annotation_prometheus_io_path]
            action: replace
            target_label: __metrics_path__
            regex: (.+)
          - source_labels: [__address__, __meta_kubernetes_pod_annotation_prometheus_io_port]
            action: replace
            regex: ([^:]+)(?::\d+)?;(\d+)
            replacement: $1:$2
            target_label: __address__
          - action: labelmap
            regex: __meta_kubernetes_pod_label_(.+)
          - source_labels: [__meta_kubernetes_namespace]
            action: replace
            target_label: kubernetes_namespace
          - source_labels: [__meta_kubernetes_pod_name]
            action: replace
            target_label: kubernetes_pod_name
      
      - job_name: 'flask-api'
        static_configs:
          - targets: ['flask-api.app.svc.cluster.local:5000']
        metrics_path: /metrics
        
      - job_name: 'redis'
        static_configs:
          - targets: ['redis.app.svc.cluster.local:9121']
EOF
    
    helm upgrade --install prometheus prometheus-community/prometheus \
        --namespace monitoring \
        --values "${MONITORING_DIR}/prometheus-values.yaml" \
        --wait \
        --timeout 5m
    
    print_success "Prometheus installed"
}

# =============================================================================
# Install Grafana
# =============================================================================

install_grafana() {
    print_header "Installing Grafana"
    
    # Create Grafana values file
    cat > "${MONITORING_DIR}/grafana-values.yaml" << 'EOF'
# Grafana Helm Values for DevSecOps Cluster

# Admin credentials
adminUser: admin
adminPassword: devsecops-admin

# Service configuration
service:
  type: NodePort
  nodePort: 30080

# Persistence
persistence:
  enabled: true
  size: 2Gi

# Resources
resources:
  requests:
    cpu: 100m
    memory: 128Mi
  limits:
    cpu: 500m
    memory: 512Mi

# Data sources
datasources:
  datasources.yaml:
    apiVersion: 1
    datasources:
      - name: Prometheus
        type: prometheus
        url: http://prometheus-server.monitoring.svc.cluster.local
        access: proxy
        isDefault: true
        editable: true

# Dashboard providers
dashboardProviders:
  dashboardproviders.yaml:
    apiVersion: 1
    providers:
      - name: 'default'
        orgId: 1
        folder: ''
        type: file
        disableDeletion: false
        editable: true
        options:
          path: /var/lib/grafana/dashboards/default

# Pre-configured dashboards
dashboards:
  default:
    kubernetes-cluster:
      gnetId: 7249
      revision: 1
      datasource: Prometheus
    node-exporter:
      gnetId: 1860
      revision: 27
      datasource: Prometheus

# Sidecar for automatic dashboard loading
sidecar:
  dashboards:
    enabled: true
    label: grafana_dashboard
    searchNamespace: monitoring
  datasources:
    enabled: true

# Grafana.ini configuration
grafana.ini:
  server:
    root_url: "%(protocol)s://%(domain)s:%(http_port)s/"
  auth.anonymous:
    enabled: true
    org_role: Viewer
  dashboards:
    default_home_dashboard_path: /var/lib/grafana/dashboards/default/golden-signals.json
EOF
    
    helm upgrade --install grafana grafana/grafana \
        --namespace monitoring \
        --values "${MONITORING_DIR}/grafana-values.yaml" \
        --wait \
        --timeout 5m
    
    print_success "Grafana installed"
    
    # Get admin password
    echo -e "\n${YELLOW}Grafana Credentials:${NC}"
    echo "  Username: admin"
    echo "  Password: devsecops-admin"
}

# =============================================================================
# Apply Custom Dashboard
# =============================================================================

apply_dashboard() {
    print_header "Applying Golden Signals Dashboard"
    
    # Apply the dashboard ConfigMap
    if [[ -f "${MONITORING_DIR}/dashboards/golden-signals.json" ]]; then
        kubectl create configmap grafana-golden-signals \
            --from-file=golden-signals.json="${MONITORING_DIR}/dashboards/golden-signals.json" \
            --namespace monitoring \
            --dry-run=client -o yaml | kubectl apply -f -
        
        kubectl label configmap grafana-golden-signals grafana_dashboard=1 \
            --namespace monitoring \
            --overwrite
        
        print_success "Golden Signals dashboard applied"
    else
        print_warning "Dashboard file not found. Please create it manually."
    fi
}

# =============================================================================
# Print Access Information
# =============================================================================

print_access_info() {
    print_header "Access Information"
    
    echo "Prometheus:"
    echo "  URL: http://localhost:30090"
    echo "  Port-forward: kubectl port-forward -n monitoring svc/prometheus-server 9090:80"
    echo ""
    echo "Grafana:"
    echo "  URL: http://localhost:30080"
    echo "  Username: admin"
    echo "  Password: devsecops-admin"
    echo "  Port-forward: kubectl port-forward -n monitoring svc/grafana 3000:80"
    echo ""
    echo "AlertManager:"
    echo "  Port-forward: kubectl port-forward -n monitoring svc/prometheus-alertmanager 9093:80"
}

# =============================================================================
# Main
# =============================================================================

main() {
    print_header "DevSecOps Monitoring Stack Installation"
    
    check_prerequisites
    setup_namespace
    add_helm_repos
    install_prometheus
    install_grafana
    apply_dashboard
    print_access_info
    
    print_header "Installation Complete!"
    echo -e "${GREEN}Monitoring stack is ready!${NC}"
}

main "$@"
