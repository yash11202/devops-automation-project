#!/bin/bash
# =============================================================================
# MASTER DEPLOYMENT SCRIPT
# =============================================================================
# End-to-end deployment: Terraform provision → Ansible configure → Verify
#
# Usage:
#   chmod +x deploy.sh
#   ./deploy.sh          # Full deployment
#   ./deploy.sh destroy  # Tear down all infrastructure
# =============================================================================

set -euo pipefail

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TERRAFORM_DIR="$PROJECT_ROOT/terraform"
ANSIBLE_DIR="$PROJECT_ROOT/ansible"

# ---- Helper Functions -------------------------------------------------------

log_info()    { echo -e "${BLUE}ℹ️  $1${NC}"; }
log_success() { echo -e "${GREEN}✅ $1${NC}"; }
log_warning() { echo -e "${YELLOW}⚠️  $1${NC}"; }
log_error()   { echo -e "${RED}❌ $1${NC}"; }

check_tool() {
    if ! command -v "$1" &> /dev/null; then
        log_error "$1 is not installed. Please install it first."
        exit 1
    fi
    log_success "$1 found: $(command -v "$1")"
}

# ---- Destroy Mode -----------------------------------------------------------

if [ "${1:-}" = "destroy" ]; then
    log_warning "DESTROYING all infrastructure..."
    cd "$TERRAFORM_DIR"
    terraform destroy -auto-approve
    log_success "Infrastructure destroyed. No more AWS charges!"
    exit 0
fi

# ---- Pre-flight Checks -----------------------------------------------------

echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║        🚀 DevOps Automation — Full Deployment 🚀           ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""

log_info "Checking required tools..."
check_tool terraform
check_tool ansible-playbook
check_tool aws
echo ""

# Verify AWS credentials
log_info "Verifying AWS credentials..."
if aws sts get-caller-identity &> /dev/null; then
    log_success "AWS credentials are valid"
else
    log_error "AWS credentials not configured. Run 'aws configure' first."
    exit 1
fi

# ---- Phase 1: Terraform Provisioning ---------------------------------------

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  📐 PHASE 1: Terraform — Infrastructure Provisioning"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

cd "$TERRAFORM_DIR"

log_info "Initializing Terraform..."
terraform init

log_info "Validating Terraform configuration..."
terraform validate

log_info "Planning infrastructure changes..."
terraform plan -out=tfplan

log_info "Applying infrastructure changes..."
terraform apply tfplan

# Capture outputs
PUBLIC_IP=$(terraform output -raw instance_public_ip)
PUBLIC_DNS=$(terraform output -raw instance_public_dns)

log_success "EC2 instance provisioned!"
log_info "Public IP: $PUBLIC_IP"
log_info "Public DNS: $PUBLIC_DNS"

# ---- Phase 2: Wait for Instance -------------------------------------------

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  ⏳ PHASE 2: Waiting for Instance Initialization"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

log_info "Waiting 30 seconds for cloud-init to complete..."
sleep 30

# ---- Phase 3: Ansible Configuration ----------------------------------------

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  🤖 PHASE 3: Ansible — Configuration Management"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

cd "$ANSIBLE_DIR"

log_info "Running Ansible playbook..."
ANSIBLE_HOST_KEY_CHECKING=False ansible-playbook -i inventory.ini playbook.yml

log_success "Ansible configuration complete!"

# ---- Phase 4: Verification -------------------------------------------------

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  🔍 PHASE 4: Verification"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

log_info "Testing HTTP response..."
HTTP_STATUS=$(curl -s -o /dev/null -w "%{http_code}" "http://$PUBLIC_IP" 2>/dev/null || echo "000")

if [ "$HTTP_STATUS" = "200" ]; then
    log_success "Website is live! HTTP Status: $HTTP_STATUS"
else
    log_warning "HTTP Status: $HTTP_STATUS (may still be starting up)"
fi

# ---- Summary ---------------------------------------------------------------

echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║           🎉 DEPLOYMENT COMPLETE! 🎉                       ║"
echo "╠══════════════════════════════════════════════════════════════╣"
echo "║                                                            ║"
echo "║  🌐 Website:  http://$PUBLIC_IP"
echo "║  🔗 DNS:      http://$PUBLIC_DNS"
echo "║  🔑 SSH:      ssh -i ~/.ssh/id_rsa ubuntu@$PUBLIC_IP"
echo "║                                                            ║"
echo "║  🧹 To destroy: ./deploy.sh destroy                       ║"
echo "║                                                            ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""
