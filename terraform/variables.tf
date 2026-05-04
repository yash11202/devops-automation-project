# =============================================================================
# VARIABLE DEFINITIONS
# =============================================================================
# All configurable parameters for the infrastructure are defined here.
# No values are hardcoded in resource definitions — everything is
# parameterized via these variables for reusability and flexibility.
#
# Override defaults by creating a `terraform.tfvars` file or by passing
# values at the command line: terraform apply -var="aws_region=eu-west-1"
# =============================================================================

# ----------------------------- General Settings ------------------------------

variable "project_name" {
  description = "Name of the project — used in resource naming and tagging"
  type        = string
  default     = "devops-automation"

  validation {
    condition     = length(var.project_name) > 0 && length(var.project_name) <= 64
    error_message = "Project name must be between 1 and 64 characters."
  }
}

variable "environment" {
  description = "Deployment environment (dev, staging, production)"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "production"], var.environment)
    error_message = "Environment must be one of: dev, staging, production."
  }
}

# ----------------------------- AWS Configuration -----------------------------

variable "aws_region" {
  description = "AWS region to deploy resources into"
  type        = string
  default     = "us-east-1"

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]$", var.aws_region))
    error_message = "AWS region must be a valid region identifier (e.g., us-east-1, eu-west-2)."
  }
}

# ----------------------------- EC2 Configuration -----------------------------

variable "instance_type" {
  description = "EC2 instance type (t2.micro for free tier eligibility)"
  type        = string
  default     = "t2.micro"

  validation {
    condition     = can(regex("^t[2-3]\\.", var.instance_type))
    error_message = "Instance type should be t2.* or t3.* for cost efficiency. Example: t2.micro, t3.small."
  }
}

variable "key_pair_name" {
  description = "Name for the AWS key pair to attach to EC2 instances"
  type        = string
  default     = "devops-key"
}

variable "public_key_path" {
  description = "Path to the SSH public key file to upload to AWS"
  type        = string
  default     = "~/.ssh/id_rsa.pub"
}

variable "private_key_path" {
  description = "Path to the SSH private key file (used for Ansible connection and SSH readiness check)"
  type        = string
  default     = "~/.ssh/id_rsa"
}

variable "root_volume_size" {
  description = "Size of the root EBS volume in GB (free tier allows up to 30 GB)"
  type        = number
  default     = 8

  validation {
    condition     = var.root_volume_size >= 8 && var.root_volume_size <= 100
    error_message = "Root volume size must be between 8 and 100 GB."
  }
}

# ----------------------------- Security Group --------------------------------

variable "allowed_ssh_cidr" {
  description = "CIDR block allowed to SSH into the instance (restrict in production!)"
  type        = string
  default     = "0.0.0.0/0" # WARNING: Open to all — restrict for production use

  validation {
    condition     = can(cidrhost(var.allowed_ssh_cidr, 0))
    error_message = "Must be a valid CIDR block (e.g., 203.0.113.0/24 or 0.0.0.0/0)."
  }
}

variable "allowed_http_cidr" {
  description = "CIDR block allowed to access HTTP (port 80)"
  type        = string
  default     = "0.0.0.0/0"

  validation {
    condition     = can(cidrhost(var.allowed_http_cidr, 0))
    error_message = "Must be a valid CIDR block."
  }
}

# ----------------------------- Ansible Integration ----------------------------

variable "ansible_user" {
  description = "SSH user for Ansible connection (default for Ubuntu AMI is 'ubuntu')"
  type        = string
  default     = "ubuntu"
}

variable "generate_ansible_inventory" {
  description = "Whether to auto-generate the Ansible inventory file after provisioning"
  type        = bool
  default     = true
}
