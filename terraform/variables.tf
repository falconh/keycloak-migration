# Terraform Variables for Keycloak v26 Migration to AWS

# General Configuration
variable "aws_region" {
  description = "AWS region where resources will be created"
  type        = string
  default     = "us-west-2"
  
  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]$", var.aws_region))
    error_message = "AWS region must be in the format xx-xxxx-x (e.g., us-west-2)."
  }
}

variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
  default     = "prod"
  
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod."
  }
}

variable "project_name" {
  description = "Name of the project"
  type        = string
  default     = "keycloak-migration"
  
  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.project_name))
    error_message = "Project name must contain only lowercase letters, numbers, and hyphens."
  }
}

variable "owner" {
  description = "Owner of the resources"
  type        = string
  default     = "devops-team"
}

# EKS Configuration Enhanced for Keycloak v26
variable "kubernetes_version" {
  description = "Kubernetes version for EKS cluster (optimized for Keycloak v26)"
  type        = string
  default     = "1.28"
  
  validation {
    condition     = can(regex("^1\\.(2[8-9]|[3-9][0-9])$", var.kubernetes_version))
    error_message = "Kubernetes version must be 1.28 or higher for Keycloak v26."
  }
}

variable "node_instance_type" {
  description = "EC2 instance type for EKS worker nodes (optimized for Keycloak v26 performance)"
  type        = string
  default     = "t3.large"
  
  validation {
    condition = contains([
      "t3.medium", "t3.large", "t3.xlarge", "t3.2xlarge",
      "m5.large", "m5.xlarge", "m5.2xlarge", "m5.4xlarge",
      "m6i.large", "m6i.xlarge", "m6i.2xlarge", "m6i.4xlarge",
      "c5.large", "c5.xlarge", "c5.2xlarge", "c5.4xlarge"
    ], var.node_instance_type)
    error_message = "Instance type must be suitable for Keycloak v26 workloads."
  }
}

variable "node_group_min_size" {
  description = "Minimum number of nodes in the EKS managed node group"
  type        = number
  default     = 3
  
  validation {
    condition     = var.node_group_min_size >= 3
    error_message = "Minimum 3 nodes required for high availability Keycloak v26 deployment."
  }
}

variable "node_group_max_size" {
  description = "Maximum number of nodes in the EKS managed node group"
  type        = number
  default     = 15
}

variable "node_group_desired_size" {
  description = "Desired number of nodes in the EKS managed node group"
  type        = number
  default     = 3
}

variable "cluster_endpoint_public_access_cidrs" {
  description = "List of CIDR blocks that can access the Amazon EKS public API server endpoint"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# RDS Configuration Enhanced for Keycloak v26
variable "postgres_version" {
  description = "PostgreSQL version for RDS instance (optimized for Keycloak v26)"
  type        = string
  default     = "15.4"
  
  validation {
    condition     = can(regex("^1[5-9]\\.", var.postgres_version))
    error_message = "PostgreSQL version must be 15.x or higher for optimal Keycloak v26 performance."
  }
}

variable "rds_instance_class" {
  description = "RDS instance class (optimized for Keycloak v26 database workload)"
  type        = string
  default     = "db.r6i.large"
  
  validation {
    condition = contains([
      "db.t3.medium", "db.t3.large", "db.t3.xlarge", "db.t3.2xlarge",
      "db.r6i.large", "db.r6i.xlarge", "db.r6i.2xlarge", "db.r6i.4xlarge",
      "db.m6i.large", "db.m6i.xlarge", "db.m6i.2xlarge", "db.m6i.4xlarge"
    ], var.rds_instance_class)
    error_message = "RDS instance class must be suitable for Keycloak v26 database requirements."
  }
}

variable "rds_allocated_storage" {
  description = "Initial allocated storage for RDS instance (GB)"
  type        = number
  default     = 200
  
  validation {
    condition     = var.rds_allocated_storage >= 100
    error_message = "Minimum 100GB storage required for Keycloak v26 database."
  }
}

variable "rds_max_allocated_storage" {
  description = "Maximum allocated storage for RDS instance (GB)"
  type        = number
  default     = 1000
}

variable "rds_backup_retention_period" {
  description = "Number of days to retain RDS backups"
  type        = number
  default     = 30
  
  validation {
    condition     = var.rds_backup_retention_period >= 7
    error_message = "Minimum 7 days backup retention required for production Keycloak v26."
  }
}

variable "database_name" {
  description = "Name of the PostgreSQL database"
  type        = string
  default     = "keycloak"
}

variable "database_username" {
  description = "Master username for the PostgreSQL database"
  type        = string
  default     = "keycloak"
}

# Load Balancer Configuration Enhanced for v26
variable "ssl_certificate_arn" {
  description = "ARN of the SSL certificate for the ALB (must be created beforehand)"
  type        = string
  default     = ""
}

variable "admin_ssl_certificate_arn" {
  description = "ARN of the SSL certificate for the admin ALB (internal)"
  type        = string
  default     = ""
}

variable "domain_name" {
  description = "Domain name for Keycloak (e.g., keycloak.yourdomain.com)"
  type        = string
  default     = ""
}

variable "admin_domain_name" {
  description = "Internal domain name for Keycloak admin interface"
  type        = string
  default     = ""
}

# Keycloak v26 Specific Configuration
variable "keycloak_version" {
  description = "Keycloak Docker image version"
  type        = string
  default     = "26.0"
  
  validation {
    condition     = can(regex("^2[6-9]\\.", var.keycloak_version))
    error_message = "Keycloak version must be 26.0 or higher for this migration."
  }
}

variable "keycloak_replicas" {
  description = "Number of Keycloak replicas for high availability"
  type        = number
  default     = 3
  
  validation {
    condition     = var.keycloak_replicas >= 2
    error_message = "Minimum 2 replicas required for high availability clustering."
  }
}

variable "keycloak_memory_request" {
  description = "Memory request for Keycloak pods (optimized for v26)"
  type        = string
  default     = "2Gi"
}

variable "keycloak_memory_limit" {
  description = "Memory limit for Keycloak pods (optimized for v26)"
  type        = string
  default     = "4Gi"
}

variable "keycloak_cpu_request" {
  description = "CPU request for Keycloak pods (optimized for v26)"
  type        = string
  default     = "1000m"
}

variable "keycloak_cpu_limit" {
  description = "CPU limit for Keycloak pods (optimized for v26)"
  type        = string
  default     = "2000m"
}

variable "keycloak_features" {
  description = "Keycloak v26 features to enable"
  type        = list(string)
  default     = ["token-exchange", "admin-fine-grained-authz", "recovery-codes", "update-email", "scripts"]
}

variable "keycloak_clustering_enabled" {
  description = "Enable Keycloak clustering with JGroups"
  type        = bool
  default     = true
}

variable "keycloak_jvm_heap_size" {
  description = "JVM heap size for Keycloak v26 (format: 2g, 4g, etc.)"
  type        = string
  default     = "2g"
  
  validation {
    condition     = can(regex("^[0-9]+[gG]$", var.keycloak_jvm_heap_size))
    error_message = "JVM heap size must be in format like '2g', '4g', etc."
  }
}

# Enhanced Monitoring and Logging for v26
variable "cloudwatch_log_retention_days" {
  description = "Number of days to retain CloudWatch logs"
  type        = number
  default     = 30
}

variable "enable_monitoring" {
  description = "Enable monitoring stack (Prometheus, Grafana)"
  type        = bool
  default     = true
}

variable "enable_detailed_monitoring" {
  description = "Enable detailed CloudWatch monitoring"
  type        = bool
  default     = true
}

variable "enable_container_insights" {
  description = "Enable Container Insights for EKS"
  type        = bool
  default     = true
}

# Enhanced Backup Configuration for v26
variable "backup_retention_days" {
  description = "Number of days to retain S3 backups"
  type        = number
  default     = 90
}

variable "enable_automated_backups" {
  description = "Enable automated backups"
  type        = bool
  default     = true
}

variable "backup_schedule" {
  description = "Cron schedule for automated backups"
  type        = string
  default     = "0 2 * * *"  # Daily at 2 AM
}

# Enhanced Security Configuration for v26
variable "enable_waf" {
  description = "Enable AWS WAF for the ALB"
  type        = bool
  default     = true
}

variable "waf_rate_limit" {
  description = "Rate limit for WAF (requests per 5 minutes)"
  type        = number
  default     = 2000
}

variable "allowed_cidr_blocks" {
  description = "List of CIDR blocks allowed to access Keycloak"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "admin_allowed_cidr_blocks" {
  description = "List of CIDR blocks allowed to access Keycloak admin interface"
  type        = list(string)
  default     = ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"]
}

variable "enable_guard_duty" {
  description = "Enable AWS GuardDuty for threat detection"
  type        = bool
  default     = true
}

# Migration Specific Configuration
variable "migration_s3_bucket" {
  description = "S3 bucket name for migration files (will be created if not exists)"
  type        = string
  default     = ""
}

variable "source_backup_path" {
  description = "Path to the source Keycloak backup files"
  type        = string
  default     = ""
}

variable "enable_migration_logging" {
  description = "Enable detailed logging during migration"
  type        = bool
  default     = true
}

# Enhanced Network Configuration for v26
variable "vpc_cidr" {
  description = "CIDR block for VPC"
  type        = string
  default     = "10.0.0.0/16"
  
  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "VPC CIDR must be a valid IPv4 CIDR block."
  }
}

variable "enable_vpn_gateway" {
  description = "Enable VPN gateway for VPC"
  type        = bool
  default     = false
}

variable "enable_nat_gateway" {
  description = "Enable NAT gateway for private subnets"
  type        = bool
  default     = true
}

variable "single_nat_gateway" {
  description = "Use a single NAT gateway for all private subnets (cost optimization)"
  type        = bool
  default     = false
}

variable "enable_vpc_flow_logs" {
  description = "Enable VPC Flow Logs for network monitoring"
  type        = bool
  default     = true
}

# Cost Optimization for v26
variable "enable_spot_instances" {
  description = "Enable spot instances for worker nodes (non-production only)"
  type        = bool
  default     = false
}

variable "spot_instance_types" {
  description = "List of instance types for spot instances"
  type        = list(string)
  default     = ["t3.large", "t3.xlarge", "m5.large", "m5.xlarge"]
}

variable "enable_scheduled_scaling" {
  description = "Enable scheduled scaling for cost optimization"
  type        = bool
  default     = false
}

# Auto Scaling Enhanced for v26
variable "enable_cluster_autoscaler" {
  description = "Enable cluster autoscaler"
  type        = bool
  default     = true
}

variable "enable_horizontal_pod_autoscaler" {
  description = "Enable horizontal pod autoscaler for Keycloak"
  type        = bool
  default     = true
}

variable "enable_vertical_pod_autoscaler" {
  description = "Enable vertical pod autoscaler for resource optimization"
  type        = bool
  default     = true
}

variable "hpa_cpu_threshold" {
  description = "CPU utilization threshold for HPA"
  type        = number
  default     = 70
}

variable "hpa_memory_threshold" {
  description = "Memory utilization threshold for HPA"
  type        = number
  default     = 80
}

# Disaster Recovery for v26
variable "enable_cross_region_backup" {
  description = "Enable cross-region backup replication"
  type        = bool
  default     = false
}

variable "backup_region" {
  description = "Secondary region for backup replication"
  type        = string
  default     = "us-east-1"
}

variable "rto_minutes" {
  description = "Recovery Time Objective in minutes"
  type        = number
  default     = 15
}

variable "rpo_minutes" {
  description = "Recovery Point Objective in minutes"
  type        = number
  default     = 60
}

# Additional Tags
variable "additional_tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "compliance_tags" {
  description = "Compliance-related tags"
  type        = map(string)
  default = {
    "Compliance" = "Required"
    "DataClass"  = "Internal"
    "Backup"     = "Required"
  }
}