# =============================================================================
# Self-Healing DevSecOps Cluster - Variables
# =============================================================================
# These variables allow customization of the cluster without modifying
# the main configuration. Override values in terraform.tfvars.
# =============================================================================

# -----------------------------------------------------------------------------
# Cluster Configuration
# -----------------------------------------------------------------------------
variable "cluster_name" {
  description = "Name of the K3d cluster"
  type        = string
  default     = "devsecops-cluster"
  
  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.cluster_name))
    error_message = "Cluster name must contain only lowercase letters, numbers, and hyphens."
  }
}

variable "server_count" {
  description = "Number of server (control plane) nodes"
  type        = number
  default     = 1
  
  validation {
    condition     = var.server_count >= 1 && var.server_count <= 3
    error_message = "Server count must be between 1 and 3."
  }
}

variable "agent_count" {
  description = "Number of agent (worker) nodes"
  type        = number
  default     = 2
  
  validation {
    condition     = var.agent_count >= 1 && var.agent_count <= 5
    error_message = "Agent count must be between 1 and 5."
  }
}

variable "k3s_image" {
  description = "K3s image to use for the cluster"
  type        = string
  default     = "rancher/k3s:v1.28.4-k3s1"
}

variable "environment" {
  description = "Environment label (dev, staging, prod)"
  type        = string
  default     = "dev"
  
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod."
  }
}

# -----------------------------------------------------------------------------
# Port Configuration
# -----------------------------------------------------------------------------
variable "api_port" {
  description = "Host port for Kubernetes API access"
  type        = number
  default     = 6550
}

variable "ingress_http_port" {
  description = "Host port for HTTP ingress"
  type        = number
  default     = 8080
}

variable "ingress_https_port" {
  description = "Host port for HTTPS ingress"
  type        = number
  default     = 8443
}

variable "grafana_port" {
  description = "Host port for Grafana dashboard"
  type        = number
  default     = 3000
}

variable "prometheus_port" {
  description = "Host port for Prometheus"
  type        = number
  default     = 9090
}

# -----------------------------------------------------------------------------
# Namespace Configuration
# -----------------------------------------------------------------------------
variable "app_namespace" {
  description = "Namespace for application workloads"
  type        = string
  default     = "app"
}

variable "monitoring_namespace" {
  description = "Namespace for monitoring stack"
  type        = string
  default     = "monitoring"
}

# -----------------------------------------------------------------------------
# Resource Limits
# -----------------------------------------------------------------------------
variable "default_cpu_limit" {
  description = "Default CPU limit for containers"
  type        = string
  default     = "500m"
}

variable "default_memory_limit" {
  description = "Default memory limit for containers"
  type        = string
  default     = "256Mi"
}

variable "namespace_cpu_quota" {
  description = "Total CPU quota for the app namespace"
  type        = string
  default     = "4"
}

variable "namespace_memory_quota" {
  description = "Total memory quota for the app namespace"
  type        = string
  default     = "4Gi"
}

# -----------------------------------------------------------------------------
# Security Configuration
# -----------------------------------------------------------------------------
variable "enable_network_policies" {
  description = "Enable Kubernetes Network Policies"
  type        = bool
  default     = true
}

variable "allowed_namespaces" {
  description = "List of namespaces allowed to communicate with app namespace"
  type        = list(string)
  default     = ["monitoring", "kube-system"]
}
