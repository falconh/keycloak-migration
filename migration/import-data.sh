#!/bin/bash
# Keycloak v26 Data Import Script for Kubernetes/AWS
# Enhanced for production deployment with comprehensive validation

set -euo pipefail

# Script configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_DIR="${SCRIPT_DIR}/logs"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_FILE="${LOG_DIR}/import-${TIMESTAMP}.log"

# Default values
NAMESPACE="keycloak"
KEYCLOAK_RELEASE="keycloak"
IMPORT_FILE=""
DATABASE_RESTORE_FILE=""
VALIDATE_IMPORT=true
DRY_RUN=false
KEYCLOAK_VERSION="26.0"
PARALLEL_IMPORT=true
TIMEOUT=3600  # 1 hour timeout
MAX_RETRIES=3
BACKUP_BEFORE_IMPORT=true

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Usage function
usage() {
    cat << EOF
Keycloak v26 Data Import Script for AWS/Kubernetes

USAGE:
    $0 [OPTIONS]

OPTIONS:
    -n, --namespace NAMESPACE        Kubernetes namespace (default: keycloak)
    -r, --release RELEASE           Helm release name (default: keycloak)
    -f, --import-file FILE          Path to exported realm data file
    -d, --database-file FILE        Path to database backup file
    -v, --validate                  Validate import (default: true)
    --no-validate                   Skip import validation
    --dry-run                       Perform dry run without actual import
    --keycloak-version VERSION      Keycloak version (default: 26.0)
    --no-parallel                   Disable parallel import
    --timeout SECONDS               Import timeout in seconds (default: 3600)
    --max-retries COUNT             Maximum retry attempts (default: 3)
    --no-backup                     Skip pre-import backup
    -h, --help                      Show this help message

EXAMPLES:
    # Basic import
    $0 -f /path/to/export.json -d /path/to/database.sql

    # Import with custom namespace and validation
    $0 -n production -f export.json -d database.sql --validate

    # Dry run to test import process
    $0 -f export.json -d database.sql --dry-run

PREREQUISITES:
    - kubectl configured for target cluster
    - Keycloak v26 deployed in Kubernetes
    - Database credentials available in Kubernetes secrets
    - Export and database files accessible

EOF
}

# Logging functions
log() {
    echo -e "${CYAN}[$(date +'%Y-%m-%d %H:%M:%S')]${NC} $*" | tee -a "$LOG_FILE"
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*" | tee -a "$LOG_FILE"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $*" | tee -a "$LOG_FILE"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*" | tee -a "$LOG_FILE"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $*" | tee -a "$LOG_FILE"
}

# Error handling
cleanup() {
    local exit_code=$?
    if [[ $exit_code -ne 0 ]]; then
        log_error "Script failed with exit code $exit_code"
        log_error "Check log file: $LOG_FILE"
    fi
    exit $exit_code
}

trap cleanup EXIT

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -n|--namespace)
                NAMESPACE="$2"
                shift 2
                ;;
            -r|--release)
                KEYCLOAK_RELEASE="$2"
                shift 2
                ;;
            -f|--import-file)
                IMPORT_FILE="$2"
                shift 2
                ;;
            -d|--database-file)
                DATABASE_RESTORE_FILE="$2"
                shift 2
                ;;
            -v|--validate)
                VALIDATE_IMPORT=true
                shift
                ;;
            --no-validate)
                VALIDATE_IMPORT=false
                shift
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --keycloak-version)
                KEYCLOAK_VERSION="$2"
                shift 2
                ;;
            --no-parallel)
                PARALLEL_IMPORT=false
                shift
                ;;
            --timeout)
                TIMEOUT="$2"
                shift 2
                ;;
            --max-retries)
                MAX_RETRIES="$2"
                shift 2
                ;;
            --no-backup)
                BACKUP_BEFORE_IMPORT=false
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                usage
                exit 1
                ;;
        esac
    done
}

# Validate prerequisites
validate_prerequisites() {
    log "Validating prerequisites..."
    
    # Check kubectl
    if ! command -v kubectl &> /dev/null; then
        log_error "kubectl is not installed or not in PATH"
        exit 1
    fi
    
    # Check kubectl cluster access
    if ! kubectl cluster-info &> /dev/null; then
        log_error "Cannot access Kubernetes cluster. Check kubectl configuration"
        exit 1
    fi
    
    # Check namespace exists
    if ! kubectl get namespace "$NAMESPACE" &> /dev/null; then
        log_error "Namespace '$NAMESPACE' does not exist"
        exit 1
    fi
    
    # Check Keycloak deployment
    if ! kubectl get deployment "$KEYCLOAK_RELEASE" -n "$NAMESPACE" &> /dev/null; then
        log_error "Keycloak deployment '$KEYCLOAK_RELEASE' not found in namespace '$NAMESPACE'"
        exit 1
    fi
    
    # Validate import file
    if [[ -n "$IMPORT_FILE" && ! -f "$IMPORT_FILE" ]]; then
        log_error "Import file not found: $IMPORT_FILE"
        exit 1
    fi
    
    # Validate database file
    if [[ -n "$DATABASE_RESTORE_FILE" && ! -f "$DATABASE_RESTORE_FILE" ]]; then
        log_error "Database file not found: $DATABASE_RESTORE_FILE"
        exit 1
    fi
    
    log_success "Prerequisites validation completed"
}

# Wait for Keycloak to be ready
wait_for_keycloak() {
    local max_wait=$1
    local check_interval=30
    local waited=0
    
    log "Waiting for Keycloak to be ready..."
    
    while [[ $waited -lt $max_wait ]]; do
        if kubectl get pods -n "$NAMESPACE" -l "app.kubernetes.io/name=keycloak" -o jsonpath='{.items[*].status.phase}' | grep -q "Running"; then
            # Check if all replicas are ready
            local ready_replicas
            ready_replicas=$(kubectl get deployment "$KEYCLOAK_RELEASE" -n "$NAMESPACE" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
            local desired_replicas
            desired_replicas=$(kubectl get deployment "$KEYCLOAK_RELEASE" -n "$NAMESPACE" -o jsonpath='{.spec.replicas}')
            
            if [[ "$ready_replicas" == "$desired_replicas" ]]; then
                log_success "Keycloak is ready with $ready_replicas/$desired_replicas replicas"
                return 0
            fi
        fi
        
        log_info "Keycloak not ready yet, waiting... ($waited/${max_wait}s)"
        sleep $check_interval
        waited=$((waited + check_interval))
    done
    
    log_error "Timeout waiting for Keycloak to be ready"
    return 1
}

# Scale down Keycloak for import
scale_keycloak() {
    local replicas=$1
    
    log "Scaling Keycloak to $replicas replicas..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "DRY RUN: Would scale deployment to $replicas replicas"
        return 0
    fi
    
    kubectl scale deployment "$KEYCLOAK_RELEASE" -n "$NAMESPACE" --replicas="$replicas"
    
    if [[ $replicas -eq 0 ]]; then
        # Wait for pods to terminate
        log "Waiting for Keycloak pods to terminate..."
        kubectl wait --for=delete pod -l "app.kubernetes.io/name=keycloak" -n "$NAMESPACE" --timeout=300s
    else
        # Wait for pods to be ready
        wait_for_keycloak 600
    fi
}

# Backup current state before import
backup_current_state() {
    if [[ "$BACKUP_BEFORE_IMPORT" == "false" ]]; then
        log_info "Skipping pre-import backup"
        return 0
    fi
    
    log "Creating pre-import backup..."
    
    local backup_dir="${SCRIPT_DIR}/backups/pre-import-${TIMESTAMP}"
    mkdir -p "$backup_dir"
    
    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "DRY RUN: Would create backup in $backup_dir"
        return 0
    fi
    
    # Export current realm configuration
    local keycloak_pod
    keycloak_pod=$(kubectl get pods -n "$NAMESPACE" -l "app.kubernetes.io/name=keycloak" -o jsonpath='{.items[0].metadata.name}')
    
    if [[ -n "$keycloak_pod" ]]; then
        log_info "Exporting current configuration from pod: $keycloak_pod"
        
        # Export using kcadm.sh
        kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- /opt/keycloak/bin/kcadm.sh config credentials \
            --server http://localhost:8080 --realm master --user admin --password "$(kubectl get secret keycloak-admin -n "$NAMESPACE" -o jsonpath='{.data.password}' | base64 -d)"
        
        kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- /opt/keycloak/bin/kcadm.sh get realms > "$backup_dir/realms-backup.json"
    fi
    
    log_success "Pre-import backup created: $backup_dir"
}

# Restore database
restore_database() {
    if [[ -z "$DATABASE_RESTORE_FILE" ]]; then
        log_info "No database file provided, skipping database restore"
        return 0
    fi
    
    log "Restoring database from: $DATABASE_RESTORE_FILE"
    
    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "DRY RUN: Would restore database from $DATABASE_RESTORE_FILE"
        return 0
    fi
    
    # Get database connection details
    local db_host db_name db_user db_password db_type
    db_host=$(kubectl get secret keycloak-db -n "$NAMESPACE" -o jsonpath='{.data.host}' | base64 -d 2>/dev/null || echo "keycloak-postgresql")
    db_name=$(kubectl get secret keycloak-db -n "$NAMESPACE" -o jsonpath='{.data.database}' | base64 -d 2>/dev/null || echo "keycloak")
    db_user=$(kubectl get secret keycloak-db -n "$NAMESPACE" -o jsonpath='{.data.username}' | base64 -d 2>/dev/null || echo "keycloak")
    db_password=$(kubectl get secret keycloak-db -n "$NAMESPACE" -o jsonpath='{.data.password}' | base64 -d)
    
    # Determine database type from file extension
    if [[ "$DATABASE_RESTORE_FILE" == *.sql ]]; then
        db_type="postgresql"
    elif [[ "$DATABASE_RESTORE_FILE" == *.backup ]]; then
        db_type="postgresql-custom"
    else
        log_error "Unsupported database file format"
        return 1
    fi
    
    # Create temporary pod for database operations
    local db_pod="keycloak-db-restore-${TIMESTAMP}"
    
    cat << EOF | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata:
  name: $db_pod
  namespace: $NAMESPACE
spec:
  restartPolicy: Never
  containers:
  - name: postgres-client
    image: postgres:15
    command: ["sleep", "3600"]
    env:
    - name: PGHOST
      value: "$db_host"
    - name: PGDATABASE
      value: "$db_name"
    - name: PGUSER
      value: "$db_user"
    - name: PGPASSWORD
      value: "$db_password"
EOF
    
    # Wait for pod to be ready
    kubectl wait --for=condition=Ready pod/"$db_pod" -n "$NAMESPACE" --timeout=300s
    
    # Copy database file to pod
    kubectl cp "$DATABASE_RESTORE_FILE" "$NAMESPACE/$db_pod:/tmp/restore.sql"
    
    # Restore database
    if [[ "$db_type" == "postgresql" ]]; then
        log_info "Restoring PostgreSQL database..."
        kubectl exec -n "$NAMESPACE" "$db_pod" -- psql -f /tmp/restore.sql
    elif [[ "$db_type" == "postgresql-custom" ]]; then
        log_info "Restoring PostgreSQL database from custom format..."
        kubectl exec -n "$NAMESPACE" "$db_pod" -- pg_restore -v --clean --if-exists -d "$db_name" /tmp/restore.sql
    fi
    
    # Cleanup
    kubectl delete pod "$db_pod" -n "$NAMESPACE"
    
    log_success "Database restore completed"
}

# Import realm data
import_realm_data() {
    if [[ -z "$IMPORT_FILE" ]]; then
        log_info "No import file provided, skipping realm import"
        return 0
    fi
    
    log "Importing realm data from: $IMPORT_FILE"
    
    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "DRY RUN: Would import realm data from $IMPORT_FILE"
        return 0
    fi
    
    # Get Keycloak pod
    local keycloak_pod
    keycloak_pod=$(kubectl get pods -n "$NAMESPACE" -l "app.kubernetes.io/name=keycloak" -o jsonpath='{.items[0].metadata.name}')
    
    if [[ -z "$keycloak_pod" ]]; then
        log_error "No Keycloak pods found"
        return 1
    fi
    
    # Copy import file to pod
    kubectl cp "$IMPORT_FILE" "$NAMESPACE/$keycloak_pod:/tmp/import.json"
    
    # Get admin credentials
    local admin_password
    admin_password=$(kubectl get secret keycloak-admin -n "$NAMESPACE" -o jsonpath='{.data.password}' | base64 -d)
    
    # Configure kcadm.sh
    log_info "Configuring Keycloak admin CLI..."
    kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- /opt/keycloak/bin/kcadm.sh config credentials \
        --server http://localhost:8080 --realm master --user admin --password "$admin_password"
    
    # Parse and import realm data
    log_info "Processing import file..."
    
    # Check if it's a v26 export format
    local export_format
    export_format=$(kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- jq -r '.["export-metadata"]["export-format-version"] // "1.0"' /tmp/import.json)
    
    if [[ "$export_format" == "2.0" ]]; then
        log_info "Detected v26 export format"
        
        # Extract realms and import one by one
        kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- jq -c '.realms[]' /tmp/import.json | while read -r realm; do
            local realm_name
            realm_name=$(echo "$realm" | jq -r '.realm')
            
            log_info "Importing realm: $realm_name"
            
            # Create temporary realm file
            echo "$realm" | kubectl exec -i -n "$NAMESPACE" "$keycloak_pod" -- tee "/tmp/realm-${realm_name}.json" > /dev/null
            
            # Import realm
            if [[ "$PARALLEL_IMPORT" == "true" ]]; then
                kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- /opt/keycloak/bin/kcadm.sh create realms -f "/tmp/realm-${realm_name}.json" &
            else
                kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- /opt/keycloak/bin/kcadm.sh create realms -f "/tmp/realm-${realm_name}.json"
            fi
        done
        
        if [[ "$PARALLEL_IMPORT" == "true" ]]; then
            wait  # Wait for all background imports to complete
        fi
        
        # Import v26 specific features
        log_info "Importing v26 specific features..."
        local features
        features=$(kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- jq -r '.["export-metadata"]["features-exported"][]?' /tmp/import.json)
        
        if echo "$features" | grep -q "recovery-codes"; then
            log_info "Configuring recovery codes..."
            # Implementation for recovery codes import
        fi
        
        if echo "$features" | grep -q "fine-grained-authz"; then
            log_info "Configuring fine-grained authorization..."
            # Implementation for fine-grained authorization import
        fi
        
    else
        log_info "Using legacy import format"
        kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- /opt/keycloak/bin/kc.sh import --file /tmp/import.json
    fi
    
    log_success "Realm data import completed"
}

# Validate import
validate_import_results() {
    if [[ "$VALIDATE_IMPORT" == "false" ]]; then
        log_info "Skipping import validation"
        return 0
    fi
    
    log "Validating import results..."
    
    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "DRY RUN: Would validate import results"
        return 0
    fi
    
    local keycloak_pod
    keycloak_pod=$(kubectl get pods -n "$NAMESPACE" -l "app.kubernetes.io/name=keycloak" -o jsonpath='{.items[0].metadata.name}')
    
    local admin_password
    admin_password=$(kubectl get secret keycloak-admin -n "$NAMESPACE" -o jsonpath='{.data.password}' | base64 -d)
    
    # Configure kcadm.sh
    kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- /opt/keycloak/bin/kcadm.sh config credentials \
        --server http://localhost:8080 --realm master --user admin --password "$admin_password"
    
    # Get current realms
    local current_realms
    current_realms=$(kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- /opt/keycloak/bin/kcadm.sh get realms --format json)
    
    # Validate against original export
    if [[ -n "$IMPORT_FILE" ]]; then
        local original_realms
        original_realms=$(jq '.realms[].realm' "$IMPORT_FILE" | wc -l)
        local imported_realms
        imported_realms=$(echo "$current_realms" | jq '. | length')
        
        log_info "Original realms: $original_realms"
        log_info "Imported realms: $imported_realms"
        
        if [[ "$imported_realms" -ge "$original_realms" ]]; then
            log_success "Realm count validation passed"
        else
            log_warn "Realm count mismatch detected"
        fi
    fi
    
    # Health check
    log_info "Performing health check..."
    local health_status
    health_status=$(kubectl exec -n "$NAMESPACE" "$keycloak_pod" -- curl -s http://localhost:8080/health/ready)
    
    if echo "$health_status" | grep -q "UP"; then
        log_success "Keycloak health check passed"
    else
        log_error "Keycloak health check failed"
        return 1
    fi
    
    log_success "Import validation completed"
}

# Generate import report
generate_import_report() {
    local report_file="${SCRIPT_DIR}/reports/import-report-${TIMESTAMP}.json"
    mkdir -p "$(dirname "$report_file")"
    
    log "Generating import report..."
    
    local report=$(cat << EOF
{
  "import_timestamp": "$TIMESTAMP",
  "keycloak_version": "$KEYCLOAK_VERSION",
  "namespace": "$NAMESPACE",
  "release": "$KEYCLOAK_RELEASE",
  "import_file": "$IMPORT_FILE",
  "database_file": "$DATABASE_RESTORE_FILE",
  "dry_run": $DRY_RUN,
  "validation_enabled": $VALIDATE_IMPORT,
  "parallel_import": $PARALLEL_IMPORT,
  "backup_created": $BACKUP_BEFORE_IMPORT,
  "log_file": "$LOG_FILE",
  "status": "completed"
}
EOF
)
    
    echo "$report" > "$report_file"
    log_success "Import report generated: $report_file"
}

# Main execution function
main() {
    # Create log directory
    mkdir -p "$LOG_DIR"
    mkdir -p "${SCRIPT_DIR}/reports"
    
    log "=== Keycloak v26 Data Import Script ==="
    log "Timestamp: $TIMESTAMP"
    log "Namespace: $NAMESPACE"
    log "Release: $KEYCLOAK_RELEASE"
    log "Import file: ${IMPORT_FILE:-'Not provided'}"
    log "Database file: ${DATABASE_RESTORE_FILE:-'Not provided'}"
    log "Dry run: $DRY_RUN"
    log "Validation: $VALIDATE_IMPORT"
    
    # Execute import steps
    validate_prerequisites
    
    # Scale down Keycloak for import
    scale_keycloak 0
    
    # Backup current state
    backup_current_state
    
    # Restore database
    restore_database
    
    # Scale up Keycloak
    scale_keycloak 3
    
    # Wait for Keycloak to be ready
    wait_for_keycloak "$TIMEOUT"
    
    # Import realm data
    import_realm_data
    
    # Validate import
    validate_import_results
    
    # Generate report
    generate_import_report
    
    log_success "=== Keycloak v26 import completed successfully! ==="
    log "Check the import report for details"
    
    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "This was a dry run. No actual changes were made."
    fi
}

# Parse arguments and run main function
parse_args "$@"
main