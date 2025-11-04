# Keycloak v26 Migration Guide: Windows Server to AWS

This comprehensive guide walks you through migrating Keycloak version 26 from Windows Server to a containerized deployment on AWS EKS.

## Table of Contents

1. [Migration Overview](#migration-overview)
2. [Pre-Migration Assessment](#pre-migration-assessment)
3. [Backup and Export](#backup-and-export)
4. [AWS Infrastructure Setup](#aws-infrastructure-setup)
5. [Keycloak Deployment](#keycloak-deployment)
6. [Data Migration](#data-migration)
7. [Testing and Validation](#testing-and-validation)
8. [DNS Cutover](#dns-cutover)
9. [Post-Migration Tasks](#post-migration-tasks)
10. [Rollback Procedures](#rollback-procedures)

## Migration Overview

### Migration Strategy

This migration follows a **lift-and-shift-plus** approach with the following phases:

1. **Assessment and Planning** (1-2 days)
2. **Infrastructure Preparation** (2-3 days)
3. **Data Migration** (1 day)
4. **Testing and Validation** (2-3 days)
5. **Production Cutover** (4-6 hours)

### Expected Downtime

- **Planned Downtime**: 2-4 hours during cutover
- **Rollback Time**: 30-60 minutes if needed
- **Full Recovery**: 4-6 hours in worst case

### Key Benefits Post-Migration

- High availability with 99.9% uptime SLA
- Auto-scaling based on load
- Enhanced security with AWS services
- Reduced operational overhead
- Better disaster recovery capabilities

## Pre-Migration Assessment

### 1. Current Environment Analysis

#### Keycloak Configuration Audit

```powershell
# Run on Windows Server to gather current configuration
$KeycloakHome = "C:\keycloak"  # Adjust path as needed

# Check Keycloak version
& "$KeycloakHome\bin\kc.bat" --version

# Export current configuration for analysis
& "$KeycloakHome\bin\kcadm.bat" config credentials --server http://localhost:8080 --realm master --user admin
& "$KeycloakHome\bin\kcadm.bat" get realms > realms-audit.json
& "$KeycloakHome\bin\kcadm.bat" get clients > clients-audit.json
```

#### Database Assessment

```powershell
# For PostgreSQL
$dbSize = psql -h localhost -U keycloak -d keycloak -c "SELECT pg_size_pretty(pg_database_size('keycloak'));"
Write-Host "Database size: $dbSize"

# Check table sizes
psql -h localhost -U keycloak -d keycloak -c "
SELECT schemaname,tablename,pg_size_pretty(pg_total_relation_size(schemaname||'.'||tablename)) as size
FROM pg_tables
WHERE schemaname='public'
ORDER BY pg_total_relation_size(schemaname||'.'||tablename) DESC;"
```

#### Resource Utilization Analysis

```powershell
# Memory usage
Get-Process -Name "*keycloak*" | Select-Object ProcessName, WorkingSet64, VirtualMemorySize64

# CPU usage over time
Get-Counter "\Processor(_Total)\% Processor Time" -SampleInterval 5 -MaxSamples 12

# Disk usage
Get-WmiObject -Class Win32_LogicalDisk | Select-Object DeviceID, Size, FreeSpace
```

### 2. Requirements Gathering

#### Performance Requirements

- **Concurrent Users**: Determine peak concurrent user load
- **Response Time**: Current and target response times
- **Throughput**: Requests per second requirements
- **Availability**: Uptime requirements and maintenance windows

#### Security Requirements

- **Authentication Methods**: SAML, OIDC, LDAP configurations
- **SSL/TLS**: Certificate requirements and renewal processes
- **Network Access**: IP restrictions and firewall rules
- **Compliance**: Any regulatory requirements (SOX, HIPAA, etc.)

#### Integration Requirements

- **Applications**: List of applications using Keycloak
- **APIs**: External API integrations
- **Databases**: Connection requirements and dependencies
- **Monitoring**: Current monitoring and alerting setup

### 3. Migration Planning

#### Timeline Planning

```
Week 1: Assessment and Infrastructure Setup
├── Day 1-2: Current environment analysis
├── Day 3-4: AWS infrastructure deployment
└── Day 5: Testing infrastructure

Week 2: Data Migration and Testing
├── Day 1-2: Database migration and validation
├── Day 3-4: Application migration and testing
└── Day 5: User acceptance testing

Week 3: Production Cutover
├── Day 1-3: Final preparations and rehearsal
├── Day 4: Production cutover
└── Day 5: Post-migration monitoring and optimization
```

#### Risk Assessment

| Risk | Impact | Probability | Mitigation |
|------|--------|-------------|------------|
| Data loss during migration | High | Low | Multiple backups, validation scripts |
| Extended downtime | Medium | Medium | Rehearsal, rollback procedures |
| Application integration issues | Medium | Medium | Testing phase, gradual rollout |
| Performance degradation | Medium | Low | Load testing, resource monitoring |

## Backup and Export

### 1. Create Comprehensive Backups

#### Keycloak Realm Export

```powershell
# Enhanced backup script for v26
.\backup\export-keycloak-data.ps1 `
    -KeycloakHome "C:\keycloak" `
    -OutputDir "C:\migration-backup" `
    -AdminPassword "your-admin-password" `
    -ExportV26Features `
    -IncludeRecoveryCodes `
    -IncludeFineGrainedAuthz `
    -ValidateExport
```

#### Database Backup

```powershell
# PostgreSQL backup
.\backup\backup-database.ps1 `
    -DatabaseType postgresql `
    -Server localhost `
    -Database keycloak `
    -Username keycloak `
    -Password "db-password" `
    -OutputDir "C:\migration-backup" `
    -V26Optimized `
    -CompressBackup
```

#### Configuration Files Backup

```powershell
# Backup Keycloak configuration files
$BackupDir = "C:\migration-backup\config"
New-Item -ItemType Directory -Path $BackupDir -Force

# Copy important configuration files
Copy-Item "$KeycloakHome\conf\*" -Destination $BackupDir -Recurse
Copy-Item "$KeycloakHome\themes\*" -Destination "$BackupDir\themes" -Recurse
Copy-Item "$KeycloakHome\providers\*" -Destination "$BackupDir\providers" -Recurse

# Backup system configuration
Export-Clixml -Path "$BackupDir\windows-services.xml" -InputObject (Get-Service | Where-Object {$_.Name -like "*keycloak*"})
```

### 2. Validation and Testing

#### Backup Integrity Check

```powershell
# Validate JSON exports
$exportFile = "C:\migration-backup\keycloak-v26-export-*.json"
try {
    $exportData = Get-Content $exportFile | ConvertFrom-Json
    Write-Host "✅ Export file is valid JSON" -ForegroundColor Green
    Write-Host "Realms found: $($exportData.realms.Count)" -ForegroundColor Yellow
} catch {
    Write-Host "❌ Export file is corrupted" -ForegroundColor Red
}

# Test database backup restore (on test server)
pg_restore --clean --verbose --dbname=keycloak_test backup.sql
```

## AWS Infrastructure Setup

### 1. Terraform Deployment

#### Initialize Terraform

```bash
cd terraform
terraform init

# Validate configuration
terraform validate
terraform fmt

# Plan deployment
terraform plan -var-file="production.tfvars" -out=tfplan

# Review plan before applying
terraform show tfplan
```

#### Deploy Infrastructure

```bash
# Apply infrastructure changes
terraform apply tfplan

# Get outputs
terraform output -json > infrastructure-outputs.json
```

#### Key Infrastructure Components

```hcl
# Example production variables
environment = "production"
cluster_name = "keycloak-prod"
cluster_version = "1.28"

# Network configuration
vpc_cidr = "10.0.0.0/16"
private_subnet_cidrs = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
public_subnet_cidrs = ["10.0.101.0/24", "10.0.102.0/24", "10.0.103.0/24"]

# Database configuration
db_instance_class = "db.r5.xlarge"
db_allocated_storage = 100
db_max_allocated_storage = 1000
db_backup_retention_period = 30

# Application configuration
keycloak_replicas = 3
keycloak_memory_request = "2Gi"
keycloak_memory_limit = "4Gi"
keycloak_cpu_request = "1"
keycloak_cpu_limit = "2"
```

### 2. Post-Infrastructure Validation

#### EKS Cluster Validation

```bash
# Update kubeconfig
aws eks update-kubeconfig --region us-east-1 --name keycloak-prod

# Verify cluster access
kubectl cluster-info
kubectl get nodes

# Check node readiness
kubectl get nodes -o wide
kubectl describe nodes
```

#### RDS Database Validation

```bash
# Test database connectivity
DB_ENDPOINT=$(terraform output -json | jq -r '.rds_endpoint.value')
psql -h $DB_ENDPOINT -U keycloak -d postgres -c '\l'
```

#### Networking Validation

```bash
# Test internal DNS resolution
nslookup keycloak-postgresql.keycloak.svc.cluster.local

# Verify security groups
aws ec2 describe-security-groups --group-ids $(terraform output -json | jq -r '.eks_security_group_id.value')
```

## Keycloak Deployment

### 1. Prepare Kubernetes Environment

#### Create Namespace and Secrets

```bash
# Apply namespace
kubectl apply -f kubernetes/namespace.yaml

# Create database secret
kubectl create secret generic keycloak-db \
  --from-literal=host="$DB_ENDPOINT" \
  --from-literal=database="keycloak" \
  --from-literal=username="keycloak" \
  --from-literal=password="$DB_PASSWORD" \
  -n keycloak

# Create admin secret
kubectl create secret generic keycloak-admin \
  --from-literal=username="admin" \
  --from-literal=password="$ADMIN_PASSWORD" \
  -n keycloak
```

#### Deploy Configuration

```bash
# Apply ConfigMap with v26 optimizations
kubectl apply -f kubernetes/configmap.yaml

# Verify configuration
kubectl get configmap keycloak-config -n keycloak -o yaml
```

### 2. Deploy Keycloak Application

#### Apply Kubernetes Manifests

```bash
# Deploy in order
kubectl apply -f kubernetes/deployment.yaml
kubectl apply -f kubernetes/service.yaml
kubectl apply -f kubernetes/ingress.yaml

# Wait for deployment to be ready
kubectl rollout status deployment/keycloak -n keycloak --timeout=600s
```

#### Verify Deployment

```bash
# Check pod status
kubectl get pods -n keycloak -l app.kubernetes.io/name=keycloak

# Check logs
kubectl logs -n keycloak deployment/keycloak --tail=100

# Test internal connectivity
kubectl exec -n keycloak deployment/keycloak -- curl -I http://localhost:8080/health/ready
```

### 3. Configure Load Balancer

#### Ingress Configuration

```yaml
# Enhanced ingress for production
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: keycloak-ingress
  namespace: keycloak
  annotations:
    kubernetes.io/ingress.class: alb
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/healthcheck-path: /health/ready
    alb.ingress.kubernetes.io/ssl-policy: ELBSecurityPolicy-TLS-1-2-2017-01
    alb.ingress.kubernetes.io/certificate-arn: arn:aws:acm:region:account:certificate/cert-id
spec:
  rules:
  - host: auth.yourdomain.com
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: keycloak
            port:
              number: 8080
```

#### SSL Certificate Setup

```bash
# Request ACM certificate
aws acm request-certificate \
  --domain-name auth.yourdomain.com \
  --validation-method DNS \
  --region us-east-1

# Update ingress with certificate ARN
kubectl patch ingress keycloak-ingress -n keycloak -p '{"metadata":{"annotations":{"alb.ingress.kubernetes.io/certificate-arn":"arn:aws:acm:region:account:certificate/cert-id"}}}'
```

## Data Migration

### 1. Database Migration

#### Restore Database

```bash
# Copy database backup to migration pod
kubectl create -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: migration-helper
  namespace: keycloak
spec:
  containers:
  - name: postgres-client
    image: postgres:15
    command: ["sleep", "3600"]
    env:
    - name: PGHOST
      valueFrom:
        secretKeyRef:
          name: keycloak-db
          key: host
    - name: PGDATABASE
      valueFrom:
        secretKeyRef:
          name: keycloak-db
          key: database
    - name: PGUSER
      valueFrom:
        secretKeyRef:
          name: keycloak-db
          key: username
    - name: PGPASSWORD
      valueFrom:
        secretKeyRef:
          name: keycloak-db
          key: password
EOF

# Wait for pod to be ready
kubectl wait --for=condition=Ready pod/migration-helper -n keycloak

# Copy backup file
kubectl cp backup.sql keycloak/migration-helper:/tmp/backup.sql

# Restore database
kubectl exec -n keycloak migration-helper -- psql -f /tmp/backup.sql
```

#### Validate Database Restore

```bash
# Check table counts
kubectl exec -n keycloak migration-helper -- psql -c "
SELECT schemaname,tablename,n_tup_ins as inserts, n_tup_upd as updates, n_tup_del as deletes 
FROM pg_stat_user_tables 
ORDER BY n_tup_ins DESC;"

# Verify critical data
kubectl exec -n keycloak migration-helper -- psql -c "SELECT realm, enabled FROM realm;"
kubectl exec -n keycloak migration-helper -- psql -c "SELECT count(*) FROM user_entity;"
```

### 2. Realm Data Import

#### Prepare Import Files

```bash
# Upload export files to pod
kubectl cp keycloak-v26-export.json keycloak/keycloak-0:/tmp/import.json

# Verify file integrity
kubectl exec -n keycloak keycloak-0 -- jq '.["export-metadata"]' /tmp/import.json
```

#### Run Import Script

```bash
# Execute migration script
./migration/import-data.sh \
  -f keycloak-v26-export.json \
  -n keycloak \
  -r keycloak \
  --validate \
  --timeout 3600

# Monitor import progress
kubectl logs -n keycloak deployment/keycloak -f
```

#### Validate Import

```bash
# Check realm import
kubectl exec -n keycloak keycloak-0 -- /opt/keycloak/bin/kcadm.sh config credentials \
  --server http://localhost:8080 --realm master --user admin --password "$ADMIN_PASSWORD"

kubectl exec -n keycloak keycloak-0 -- /opt/keycloak/bin/kcadm.sh get realms

# Verify users and clients
kubectl exec -n keycloak keycloak-0 -- /opt/keycloak/bin/kcadm.sh get users -r myrealm
kubectl exec -n keycloak keycloak-0 -- /opt/keycloak/bin/kcadm.sh get clients -r myrealm
```

### 3. Configuration Migration

#### Theme Migration

```bash
# Copy custom themes
kubectl cp themes/ keycloak/keycloak-0:/opt/keycloak/themes/

# Restart deployment to pick up themes
kubectl rollout restart deployment/keycloak -n keycloak
kubectl rollout status deployment/keycloak -n keycloak
```

#### Provider Migration

```bash
# Copy custom providers
kubectl cp providers/ keycloak/keycloak-0:/opt/keycloak/providers/

# Update deployment to include providers
kubectl patch deployment keycloak -n keycloak -p '{"spec":{"template":{"spec":{"containers":[{"name":"keycloak","env":[{"name":"KC_SPI_CUSTOM_ENABLED","value":"true"}]}]}}}}'
```

## Testing and Validation

### 1. Functional Testing

#### Authentication Testing

```bash
# Test admin console access
curl -I https://auth.yourdomain.com/admin/

# Test OIDC endpoint
curl https://auth.yourdomain.com/realms/myrealm/.well-known/openid_configuration

# Test user authentication
curl -X POST https://auth.yourdomain.com/realms/myrealm/protocol/openid-connect/token \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "username=testuser&password=testpass&grant_type=password&client_id=test-client"
```

#### Application Integration Testing

```bash
# Test application redirects
curl -I https://app.yourdomain.com/login

# Verify SAML metadata
curl https://auth.yourdomain.com/realms/myrealm/protocol/saml/descriptor

# Test logout functionality
curl -X POST https://auth.yourdomain.com/realms/myrealm/protocol/openid-connect/logout
```

### 2. Performance Testing

#### Load Testing

```bash
# Install k6 for load testing
kubectl apply -f - <<EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: loadtest-script
  namespace: keycloak
data:
  script.js: |
    import http from 'k6/http';
    import { check } from 'k6';
    
    export let options = {
      stages: [
        { duration: '5m', target: 100 },
        { duration: '10m', target: 100 },
        { duration: '5m', target: 0 },
      ],
    };
    
    export default function() {
      let response = http.get('https://auth.yourdomain.com/realms/myrealm/.well-known/openid_configuration');
      check(response, {
        'status is 200': (r) => r.status === 200,
        'response time < 1000ms': (r) => r.timings.duration < 1000,
      });
    }
EOF

# Run load test
kubectl run loadtest --image=loadimpact/k6:latest --rm -i --restart=Never -- run - <script.js
```

#### Database Performance

```bash
# Monitor database connections
kubectl exec -n keycloak migration-helper -- psql -c "
SELECT state, count(*) 
FROM pg_stat_activity 
WHERE datname='keycloak' 
GROUP BY state;"

# Check slow queries
kubectl exec -n keycloak migration-helper -- psql -c "
SELECT query, calls, total_time, mean_time 
FROM pg_stat_statements 
ORDER BY mean_time DESC 
LIMIT 10;"
```

### 3. Security Testing

#### SSL/TLS Validation

```bash
# Test SSL configuration
openssl s_client -connect auth.yourdomain.com:443 -servername auth.yourdomain.com

# Check certificate details
curl -vI https://auth.yourdomain.com 2>&1 | grep -E "(expire|subject|issuer)"

# Test HSTS headers
curl -I https://auth.yourdomain.com | grep -i strict
```

#### Security Headers

```bash
# Test security headers
curl -I https://auth.yourdomain.com | grep -E "(X-Frame-Options|X-Content-Type-Options|X-XSS-Protection|Content-Security-Policy)"
```

## DNS Cutover

### 1. Pre-Cutover Preparation

#### DNS TTL Reduction

```bash
# Reduce TTL to 300 seconds (5 minutes) 24 hours before cutover
aws route53 change-resource-record-sets \
  --hosted-zone-id Z123456789 \
  --change-batch '{
    "Changes": [{
      "Action": "UPSERT",
      "ResourceRecordSet": {
        "Name": "auth.yourdomain.com",
        "Type": "A",
        "TTL": 300,
        "ResourceRecords": [{"Value": "OLD_IP_ADDRESS"}]
      }
    }]
  }'
```

#### Final Validation

```bash
# Verify new environment is ready
kubectl get ingress -n keycloak
kubectl get pods -n keycloak
curl -I https://auth.yourdomain.com/health/ready

# Test with host header override
curl -H "Host: auth.yourdomain.com" http://NEW_ALB_ADDRESS/health/ready
```

### 2. Cutover Execution

#### Update DNS Records

```bash
# Get ALB address
ALB_ADDRESS=$(kubectl get ingress keycloak-ingress -n keycloak -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')

# Update Route53 record
aws route53 change-resource-record-sets \
  --hosted-zone-id Z123456789 \
  --change-batch '{
    "Changes": [{
      "Action": "UPSERT",
      "ResourceRecordSet": {
        "Name": "auth.yourdomain.com",
        "Type": "CNAME",
        "TTL": 300,
        "ResourceRecords": [{"Value": "'$ALB_ADDRESS'"}]
      }
    }]
  }'
```

#### Monitor Cutover

```bash
# Monitor DNS propagation
while true; do
  echo "$(date): $(dig +short auth.yourdomain.com)"
  sleep 30
done

# Monitor application traffic
kubectl top pods -n keycloak
kubectl logs -n keycloak deployment/keycloak --tail=100 -f
```

### 3. Post-Cutover Validation

#### End-to-End Testing

```bash
# Test complete authentication flow
curl -L https://auth.yourdomain.com/realms/myrealm/account/

# Test application integration
./test-scripts/integration-test.sh

# Verify user login
./test-scripts/user-login-test.sh
```

## Post-Migration Tasks

### 1. Monitoring Setup

#### CloudWatch Alarms

```bash
# Create CloudWatch alarms
aws cloudwatch put-metric-alarm \
  --alarm-name "Keycloak-HighCPU" \
  --alarm-description "Keycloak CPU utilization high" \
  --metric-name CPUUtilization \
  --namespace AWS/EKS \
  --statistic Average \
  --period 300 \
  --threshold 80 \
  --comparison-operator GreaterThanThreshold \
  --evaluation-periods 2
```

#### Log Aggregation

```bash
# Deploy Fluent Bit for log collection
kubectl apply -f https://raw.githubusercontent.com/aws/aws-for-fluent-bit/mainline/examples/fluent-bit/fluent-bit.yaml

# Configure log groups
aws logs create-log-group --log-group-name /aws/eks/keycloak/application
aws logs create-log-group --log-group-name /aws/eks/keycloak/audit
```

### 2. Backup Configuration

#### Automated Backups

```bash
# Create backup CronJob
kubectl apply -f - <<EOF
apiVersion: batch/v1
kind: CronJob
metadata:
  name: keycloak-backup
  namespace: keycloak
spec:
  schedule: "0 2 * * *"  # Daily at 2 AM
  jobTemplate:
    spec:
      template:
        spec:
          containers:
          - name: backup
            image: postgres:15
            command: ["/bin/bash"]
            args:
            - -c
            - |
              pg_dump -h \$PGHOST -U \$PGUSER -d \$PGDATABASE | \
              aws s3 cp - s3://keycloak-backups/\$(date +%Y%m%d-%H%M%S).sql
            env:
            - name: PGHOST
              valueFrom:
                secretKeyRef:
                  name: keycloak-db
                  key: host
            # ... other env vars
          restartPolicy: OnFailure
EOF
```

### 3. Performance Optimization

#### Auto-scaling Configuration

```bash
# Configure HPA
kubectl apply -f - <<EOF
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: keycloak-hpa
  namespace: keycloak
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: keycloak
  minReplicas: 3
  maxReplicas: 10
  metrics:
  - type: Resource
    resource:
      name: cpu
      target:
        type: Utilization
        averageUtilization: 70
  - type: Resource
    resource:
      name: memory
      target:
        type: Utilization
        averageUtilization: 80
EOF
```

### 4. Security Hardening

#### Network Policies

```bash
# Apply network policies
kubectl apply -f - <<EOF
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: keycloak-network-policy
  namespace: keycloak
spec:
  podSelector:
    matchLabels:
      app.kubernetes.io/name: keycloak
  policyTypes:
  - Ingress
  - Egress
  ingress:
  - from:
    - namespaceSelector:
        matchLabels:
          name: ingress-nginx
    ports:
    - protocol: TCP
      port: 8080
  egress:
  - to: []
    ports:
    - protocol: TCP
      port: 5432  # PostgreSQL
    - protocol: TCP
      port: 53   # DNS
    - protocol: UDP
      port: 53   # DNS
EOF
```

## Rollback Procedures

### 1. Emergency Rollback

#### DNS Rollback

```bash
# Immediately revert DNS to old server
aws route53 change-resource-record-sets \
  --hosted-zone-id Z123456789 \
  --change-batch '{
    "Changes": [{
      "Action": "UPSERT",
      "ResourceRecordSet": {
        "Name": "auth.yourdomain.com",
        "Type": "A",
        "TTL": 60,
        "ResourceRecords": [{"Value": "OLD_SERVER_IP"}]
      }
    }]
  }'

# Restart old Keycloak service
# On Windows Server:
# Start-Service -Name "Keycloak"
```

#### Validate Rollback

```bash
# Test old server functionality
curl -I http://OLD_SERVER_IP:8080/health

# Monitor DNS propagation
dig auth.yourdomain.com

# Test authentication
curl -X POST http://OLD_SERVER_IP:8080/realms/myrealm/protocol/openid-connect/token \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "username=testuser&password=testpass&grant_type=password&client_id=test-client"
```

### 2. Planned Rollback

#### Data Synchronization

```bash
# Export current data from new environment
kubectl exec -n keycloak keycloak-0 -- /opt/keycloak/bin/kcadm.sh config credentials \
  --server http://localhost:8080 --realm master --user admin --password "$ADMIN_PASSWORD"

kubectl exec -n keycloak keycloak-0 -- /opt/keycloak/bin/kcadm.sh get realms > rollback-realms.json

# Import to old server (if needed)
# Use the original import scripts on Windows Server
```

#### Infrastructure Cleanup

```bash
# Scale down Kubernetes deployment
kubectl scale deployment keycloak -n keycloak --replicas=0

# Optional: Destroy AWS infrastructure (if permanent rollback)
# terraform destroy -var-file="production.tfvars"
```

## Troubleshooting Common Issues

### Database Connection Issues

```bash
# Check database connectivity
kubectl exec -n keycloak keycloak-0 -- nc -zv keycloak-postgresql 5432

# Verify credentials
kubectl get secret keycloak-db -n keycloak -o yaml | base64 -d

# Check database logs
kubectl logs -n keycloak statefulset/postgresql
```

### Pod Startup Issues

```bash
# Check pod events
kubectl describe pod -n keycloak -l app.kubernetes.io/name=keycloak

# Review logs
kubectl logs -n keycloak deployment/keycloak --previous

# Check resource constraints
kubectl top pods -n keycloak
```

### Performance Issues

```bash
# Monitor resource usage
kubectl top nodes
kubectl top pods -n keycloak

# Check HPA status
kubectl get hpa -n keycloak

# Database performance
kubectl exec -n keycloak migration-helper -- psql -c "SELECT * FROM pg_stat_activity WHERE state = 'active';"
```

## Success Criteria

### Technical Metrics

- [ ] All realms imported successfully
- [ ] User authentication working across all applications
- [ ] Response times < 2 seconds for authentication
- [ ] Database performance within acceptable limits
- [ ] SSL certificates properly configured
- [ ] Monitoring and alerting active

### Business Metrics

- [ ] Zero data loss during migration
- [ ] Downtime within planned window
- [ ] All integrations functioning
- [ ] User experience unchanged or improved
- [ ] Compliance requirements maintained

---

This migration guide provides a comprehensive roadmap for successfully migrating Keycloak v26 from Windows Server to AWS. Follow each section carefully and adapt the procedures to your specific environment requirements.