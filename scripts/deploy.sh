#!/bin/bash
# =============================================================================
# Quick Start Deployment Script
# =============================================================================
# This script automates the complete deployment of the DevSecOps cluster
# =============================================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

print_header() {
    echo -e "\n${BLUE}============================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}============================================${NC}\n"
}

print_step() {
    echo -e "${GREEN}➜ $1${NC}"
}

print_error() {
    echo -e "${RED}✗ $1${NC}"
}

# Check prerequisites
check_prerequisites() {
    print_header "Checking Prerequisites"
    
    local missing=()
    
    command -v docker &>/dev/null || missing+=("docker")
    command -v kubectl &>/dev/null || missing+=("kubectl")
    command -v terraform &>/dev/null || missing+=("terraform")
    command -v helm &>/dev/null || missing+=("helm")
    command -v k3d &>/dev/null || missing+=("k3d")
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        print_error "Missing required tools: ${missing[*]}"
        echo "Please install them before continuing."
        exit 1
    fi
    
    print_step "All prerequisites met ✓"
}

# Provision cluster
provision_cluster() {
    print_header "Provisioning K3d Cluster"
    
    cd "${PROJECT_ROOT}/terraform"
    
    # Check if cluster exists
    if k3d cluster list | grep -q "devsecops-cluster"; then
        print_step "Cluster already exists, skipping creation"
    else
        print_step "Initializing Terraform..."
        terraform init
        
        print_step "Creating cluster..."
        terraform apply -auto-approve
    fi
    
    # Configure kubectl
    print_step "Configuring kubectl..."
    export KUBECONFIG=$(k3d kubeconfig write devsecops-cluster)
    
    # Wait for nodes
    print_step "Waiting for nodes to be ready..."
    kubectl wait --for=condition=Ready nodes --all --timeout=120s
}

# Deploy application
deploy_application() {
    print_header "Deploying Application"
    
    cd "${PROJECT_ROOT}"
    
    print_step "Creating namespace and resource controls..."
    kubectl apply -f k8s/base/namespace.yaml
    
    print_step "Deploying Flask API..."
    kubectl apply -f k8s/base/flask-api-deployment.yaml
    
    print_step "Deploying Redis..."
    kubectl apply -f k8s/base/redis-deployment.yaml
    
    print_step "Applying Network Policies..."
    kubectl apply -f k8s/security/network-policies.yaml
    
    print_step "Applying Pod Security..."
    kubectl apply -f k8s/security/pod-security.yaml
    
    print_step "Waiting for deployments..."
    kubectl wait --for=condition=Available deployment/flask-api -n app --timeout=180s || true
    kubectl wait --for=condition=Available deployment/redis -n app --timeout=180s || true
}

# Install monitoring
install_monitoring() {
    print_header "Installing Monitoring Stack"
    
    cd "${PROJECT_ROOT}"
    chmod +x monitoring/install-monitoring.sh
    ./monitoring/install-monitoring.sh
}

# Verify deployment
verify_deployment() {
    print_header "Verifying Deployment"
    
    echo -e "\n${YELLOW}Pods:${NC}"
    kubectl get pods -n app
    
    echo -e "\n${YELLOW}Services:${NC}"
    kubectl get svc -n app
    
    echo -e "\n${YELLOW}Network Policies:${NC}"
    kubectl get networkpolicies -n app
    
    echo -e "\n${YELLOW}Resource Quotas:${NC}"
    kubectl describe resourcequota -n app | head -20
}

# Print access info
print_access_info() {
    print_header "Access Information"
    
    echo "Flask API:"
    echo "  kubectl port-forward -n app svc/flask-api 5000:5000"
    echo "  curl http://localhost:5000/api/v1/system"
    echo ""
    echo "Grafana:"
    echo "  kubectl port-forward -n monitoring svc/grafana 3000:80"
    echo "  URL: http://localhost:3000"
    echo "  Username: admin"
    echo "  Password: devsecops-admin"
    echo ""
    echo "Prometheus:"
    echo "  kubectl port-forward -n monitoring svc/prometheus-server 9090:80"
    echo "  URL: http://localhost:9090"
}

# Main
main() {
    print_header "DevSecOps Cluster Deployment"
    
    check_prerequisites
    provision_cluster
    deploy_application
    install_monitoring
    verify_deployment
    print_access_info
    
    print_header "Deployment Complete! 🎉"
}

main "$@"
