#!/bin/bash
# =============================================================================
# Security Scanning Script using Trivy
# =============================================================================
# This script performs comprehensive security scanning:
# - Container image vulnerability scanning
# - Kubernetes manifest misconfiguration detection
# - Secret detection in code/configs
# =============================================================================

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
REPORT_DIR="${PROJECT_ROOT}/security-reports"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")

# Images to scan
IMAGES=(
    "python:3.11-slim"
    "redis:7-alpine"
    "oliver006/redis_exporter:latest"
    "prom/prometheus:latest"
    "grafana/grafana:latest"
)

# Severity threshold (CRITICAL, HIGH, MEDIUM, LOW, UNKNOWN)
SEVERITY_THRESHOLD="${SEVERITY_THRESHOLD:-HIGH,CRITICAL}"

# =============================================================================
# Functions
# =============================================================================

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

check_trivy() {
    if ! command -v trivy &> /dev/null; then
        print_warning "Trivy not found. Installing..."
        
        # Install Trivy
        if [[ "$OSTYPE" == "linux-gnu"* ]]; then
            curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin
        elif [[ "$OSTYPE" == "darwin"* ]]; then
            brew install trivy
        else
            print_error "Unsupported OS. Please install Trivy manually."
            exit 1
        fi
    fi
    
    print_success "Trivy version: $(trivy --version | head -n 1)"
}

create_report_dir() {
    mkdir -p "${REPORT_DIR}"
    print_success "Report directory: ${REPORT_DIR}"
}

scan_image() {
    local image=$1
    local image_name=$(echo "$image" | tr '/:' '_')
    local report_file="${REPORT_DIR}/image_${image_name}_${TIMESTAMP}.json"
    
    echo -e "\n${YELLOW}Scanning image: ${image}${NC}"
    
    trivy image \
        --severity "${SEVERITY_THRESHOLD}" \
        --format json \
        --output "${report_file}" \
        --ignore-unfixed \
        "${image}" 2>/dev/null || true
    
    # Parse and display summary
    if [[ -f "${report_file}" ]]; then
        local vulns=$(jq '[.Results[]?.Vulnerabilities // [] | length] | add // 0' "${report_file}")
        
        if [[ "$vulns" -gt 0 ]]; then
            print_warning "Found ${vulns} vulnerabilities in ${image}"
            
            # Show critical/high vulns
            jq -r '.Results[]?.Vulnerabilities[]? | select(.Severity == "CRITICAL" or .Severity == "HIGH") | "\(.Severity): \(.VulnerabilityID) - \(.PkgName) (\(.InstalledVersion) -> \(.FixedVersion // "no fix"))"' "${report_file}" | head -10
        else
            print_success "No ${SEVERITY_THRESHOLD} vulnerabilities found in ${image}"
        fi
    fi
}

scan_kubernetes_manifests() {
    print_header "Scanning Kubernetes Manifests for Misconfigurations"
    
    local k8s_dir="${PROJECT_ROOT}/k8s"
    local report_file="${REPORT_DIR}/k8s_misconfig_${TIMESTAMP}.json"
    
    if [[ -d "${k8s_dir}" ]]; then
        trivy config \
            --severity "${SEVERITY_THRESHOLD}" \
            --format json \
            --output "${report_file}" \
            "${k8s_dir}" 2>/dev/null || true
        
        if [[ -f "${report_file}" ]]; then
            local issues=$(jq '[.Results[]?.Misconfigurations // [] | length] | add // 0' "${report_file}")
            
            if [[ "$issues" -gt 0 ]]; then
                print_warning "Found ${issues} misconfigurations in Kubernetes manifests"
                
                # Show issues
                jq -r '.Results[]?.Misconfigurations[]? | "\(.Severity): \(.Title) - \(.Message)"' "${report_file}" | head -10
            else
                print_success "No ${SEVERITY_THRESHOLD} misconfigurations found"
            fi
        fi
    else
        print_warning "Kubernetes manifests directory not found: ${k8s_dir}"
    fi
}

scan_filesystem() {
    print_header "Scanning Filesystem for Secrets and Vulnerabilities"
    
    local report_file="${REPORT_DIR}/filesystem_${TIMESTAMP}.json"
    
    trivy fs \
        --severity "${SEVERITY_THRESHOLD}" \
        --format json \
        --output "${report_file}" \
        --scanners vuln,secret,misconfig \
        "${PROJECT_ROOT}" 2>/dev/null || true
    
    if [[ -f "${report_file}" ]]; then
        # Check for secrets
        local secrets=$(jq '[.Results[]?.Secrets // [] | length] | add // 0' "${report_file}")
        
        if [[ "$secrets" -gt 0 ]]; then
            print_error "Found ${secrets} exposed secrets!"
            jq -r '.Results[]?.Secrets[]? | "SECRET: \(.RuleID) in \(.Target)"' "${report_file}"
        else
            print_success "No exposed secrets found"
        fi
    fi
}

generate_html_report() {
    print_header "Generating HTML Report"
    
    local html_report="${REPORT_DIR}/security_report_${TIMESTAMP}.html"
    
    cat > "${html_report}" << 'EOF'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Security Scan Report</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; margin: 40px; background: #f5f5f5; }
        .container { max-width: 1200px; margin: 0 auto; background: white; padding: 30px; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
        h1 { color: #333; border-bottom: 2px solid #007bff; padding-bottom: 10px; }
        h2 { color: #555; margin-top: 30px; }
        .severity-critical { color: #dc3545; font-weight: bold; }
        .severity-high { color: #fd7e14; font-weight: bold; }
        .severity-medium { color: #ffc107; }
        .severity-low { color: #28a745; }
        table { width: 100%; border-collapse: collapse; margin: 20px 0; }
        th, td { padding: 12px; text-align: left; border-bottom: 1px solid #ddd; }
        th { background: #f8f9fa; font-weight: 600; }
        .summary { display: flex; gap: 20px; margin: 20px 0; }
        .summary-card { flex: 1; padding: 20px; border-radius: 8px; text-align: center; }
        .summary-card.critical { background: #f8d7da; }
        .summary-card.high { background: #fff3cd; }
        .summary-card.passed { background: #d4edda; }
        .timestamp { color: #666; font-size: 0.9em; }
    </style>
</head>
<body>
    <div class="container">
        <h1>🔒 Security Scan Report</h1>
        <p class="timestamp">Generated: TIMESTAMP_PLACEHOLDER</p>
        
        <div class="summary">
            <div class="summary-card passed">
                <h3>Scans Completed</h3>
                <p>Images, K8s Manifests, Filesystem</p>
            </div>
        </div>
        
        <h2>📦 Image Scans</h2>
        <p>Scanned images for vulnerabilities. See JSON reports for details.</p>
        
        <h2>☸️ Kubernetes Manifest Analysis</h2>
        <p>Checked for security misconfigurations in deployment manifests.</p>
        
        <h2>🔍 Filesystem Scan</h2>
        <p>Scanned for exposed secrets and vulnerable dependencies.</p>
        
        <h2>📋 Recommendations</h2>
        <ul>
            <li>Update base images regularly</li>
            <li>Use minimal base images (alpine, distroless)</li>
            <li>Implement Pod Security Standards</li>
            <li>Enable Network Policies</li>
            <li>Use secrets management (not hardcoded)</li>
        </ul>
    </div>
</body>
</html>
EOF

    sed -i "s/TIMESTAMP_PLACEHOLDER/${TIMESTAMP}/" "${html_report}"
    print_success "HTML report generated: ${html_report}"
}

generate_summary() {
    print_header "Security Scan Summary"
    
    echo "Scan completed at: $(date)"
    echo "Reports saved to: ${REPORT_DIR}"
    echo ""
    echo "Files generated:"
    ls -la "${REPORT_DIR}"/*"${TIMESTAMP}"* 2>/dev/null || echo "No reports generated"
}

# =============================================================================
# Main Execution
# =============================================================================

main() {
    print_header "DevSecOps Security Scanner"
    
    # Initialize
    check_trivy
    create_report_dir
    
    # Scan container images
    print_header "Scanning Container Images"
    for image in "${IMAGES[@]}"; do
        scan_image "$image"
    done
    
    # Scan Kubernetes manifests
    scan_kubernetes_manifests
    
    # Scan filesystem
    scan_filesystem
    
    # Generate reports
    generate_html_report
    generate_summary
    
    print_header "Scan Complete"
    echo -e "${GREEN}All security scans completed successfully!${NC}"
}

# Run if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
