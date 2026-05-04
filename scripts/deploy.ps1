# =============================================================================
# MASTER DEPLOYMENT SCRIPT (PowerShell — Windows / Cross-Platform)
# =============================================================================
# End-to-end deployment: Terraform provision → Ansible configure → Verify
#
# Usage (from the scripts/ directory):
#   .\deploy.ps1              # Full deployment
#   .\deploy.ps1 -Destroy     # Tear down all infrastructure
#   .\deploy.ps1 -SkipAnsible # Only provision (skip Ansible)
#
# NOTE: Ansible does not run natively on Windows. This script assumes you
# are running Ansible from WSL2. If using WSL2, the script will invoke
# Ansible via `wsl` command.
# =============================================================================

param(
    [switch]$Destroy,
    [switch]$SkipAnsible,
    [switch]$AutoApprove
)

$ErrorActionPreference = "Stop"

# ---- Configuration ----------------------------------------------------------
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$TerraformDir = Join-Path $ProjectRoot "terraform"
$AnsibleDir = Join-Path $ProjectRoot "ansible"

# ---- Helper Functions -------------------------------------------------------
function Write-Info    { param($msg) Write-Host "  ℹ️  $msg" -ForegroundColor Cyan }
function Write-Success { param($msg) Write-Host "  ✅ $msg" -ForegroundColor Green }
function Write-Warn    { param($msg) Write-Host "  ⚠️  $msg" -ForegroundColor Yellow }
function Write-Err     { param($msg) Write-Host "  ❌ $msg" -ForegroundColor Red }

function Test-Command {
    param($Name)
    if (Get-Command $Name -ErrorAction SilentlyContinue) {
        Write-Success "$Name found: $($(Get-Command $Name).Source)"
        return $true
    } else {
        Write-Err "$Name is not installed."
        return $false
    }
}

# ---- Destroy Mode -----------------------------------------------------------
if ($Destroy) {
    Write-Warn "DESTROYING all infrastructure..."
    Push-Location $TerraformDir
    try {
        terraform destroy -auto-approve
        Write-Success "Infrastructure destroyed. No more AWS charges!"
    } finally {
        Pop-Location
    }
    exit 0
}

# ---- Banner -----------------------------------------------------------------
Write-Host ""
Write-Host "╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Magenta
Write-Host "║      🚀 DevOps Automation — Full Deployment (PS) 🚀       ║" -ForegroundColor Magenta
Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Magenta
Write-Host ""

# ---- Pre-flight Checks -----------------------------------------------------
Write-Info "Checking required tools..."
$allToolsPresent = $true
$allToolsPresent = (Test-Command "terraform") -and $allToolsPresent
$allToolsPresent = (Test-Command "aws") -and $allToolsPresent

if (-not $allToolsPresent) {
    Write-Err "Missing required tools. Please install them first."
    exit 1
}

# Verify AWS credentials
Write-Info "Verifying AWS credentials..."
try {
    aws sts get-caller-identity | Out-Null
    Write-Success "AWS credentials are valid"
} catch {
    Write-Err "AWS credentials not configured. Run 'aws configure' first."
    exit 1
}

# ---- Phase 1: Terraform Provisioning ---------------------------------------
Write-Host ""
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor DarkGray
Write-Host "  📐 PHASE 1: Terraform — Infrastructure Provisioning" -ForegroundColor White
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor DarkGray
Write-Host ""

Push-Location $TerraformDir
try {
    Write-Info "Initializing Terraform..."
    terraform init
    if ($LASTEXITCODE -ne 0) { throw "Terraform init failed" }

    Write-Info "Validating configuration..."
    terraform validate
    if ($LASTEXITCODE -ne 0) { throw "Terraform validate failed" }

    Write-Info "Planning infrastructure..."
    terraform plan -out=tfplan
    if ($LASTEXITCODE -ne 0) { throw "Terraform plan failed" }

    Write-Info "Applying infrastructure..."
    if ($AutoApprove) {
        terraform apply -auto-approve tfplan
    } else {
        terraform apply tfplan
    }
    if ($LASTEXITCODE -ne 0) { throw "Terraform apply failed" }

    # Capture outputs
    $PublicIP = terraform output -raw instance_public_ip
    $PublicDNS = terraform output -raw instance_public_dns

    Write-Success "EC2 instance provisioned!"
    Write-Info "Public IP: $PublicIP"
    Write-Info "Public DNS: $PublicDNS"

} finally {
    Pop-Location
}

# ---- Phase 2: Wait for Instance -------------------------------------------
Write-Host ""
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor DarkGray
Write-Host "  ⏳ PHASE 2: Waiting for Instance Initialization" -ForegroundColor White
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor DarkGray
Write-Host ""

Write-Info "Waiting 30 seconds for cloud-init to complete..."
Start-Sleep -Seconds 30

# ---- Phase 3: Ansible Configuration ----------------------------------------
if (-not $SkipAnsible) {
    Write-Host ""
    Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor DarkGray
    Write-Host "  🤖 PHASE 3: Ansible — Configuration Management" -ForegroundColor White
    Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor DarkGray
    Write-Host ""

    # Check if running in WSL or native Linux/macOS
    $ansibleCmd = Get-Command "ansible-playbook" -ErrorAction SilentlyContinue
    if ($ansibleCmd) {
        Write-Info "Running Ansible playbook (native)..."
        Push-Location $AnsibleDir
        try {
            $env:ANSIBLE_HOST_KEY_CHECKING = "False"
            ansible-playbook -i inventory.ini playbook.yml
        } finally {
            Pop-Location
        }
    } else {
        # Try running via WSL
        Write-Info "Ansible not found natively. Attempting via WSL..."
        $wslAnsibleDir = wsl wslpath -u "$AnsibleDir"
        wsl bash -c "cd '$wslAnsibleDir' && ANSIBLE_HOST_KEY_CHECKING=False ansible-playbook -i inventory.ini playbook.yml"
    }

    Write-Success "Ansible configuration complete!"
} else {
    Write-Warn "Skipping Ansible (--SkipAnsible flag set)"
}

# ---- Phase 4: Verification -------------------------------------------------
Write-Host ""
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor DarkGray
Write-Host "  🔍 PHASE 4: Verification" -ForegroundColor White
Write-Host "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" -ForegroundColor DarkGray
Write-Host ""

Write-Info "Testing HTTP response..."
try {
    $response = Invoke-WebRequest -Uri "http://$PublicIP" -UseBasicParsing -TimeoutSec 10
    if ($response.StatusCode -eq 200) {
        Write-Success "Website is live! HTTP Status: $($response.StatusCode)"
    } else {
        Write-Warn "HTTP Status: $($response.StatusCode)"
    }
} catch {
    Write-Warn "Could not reach website yet (may still be starting up)"
}

# ---- Summary ---------------------------------------------------------------
Write-Host ""
Write-Host "╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Green
Write-Host "║           🎉 DEPLOYMENT COMPLETE! 🎉                       ║" -ForegroundColor Green
Write-Host "╠══════════════════════════════════════════════════════════════╣" -ForegroundColor Green
Write-Host "║                                                            ║" -ForegroundColor Green
Write-Host "║  🌐 Website:  http://$PublicIP" -ForegroundColor Green
Write-Host "║  🔗 DNS:      http://$PublicDNS" -ForegroundColor Green
Write-Host "║  🔑 SSH:      ssh -i ~/.ssh/id_rsa ubuntu@$PublicIP" -ForegroundColor Green
Write-Host "║                                                            ║" -ForegroundColor Green
Write-Host "║  🧹 Destroy:  .\deploy.ps1 -Destroy                       ║" -ForegroundColor Green
Write-Host "║                                                            ║" -ForegroundColor Green
Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Green
Write-Host ""
