# =============================================================================
# PROVIDER CONFIGURATION
# =============================================================================
# This file configures the AWS provider for Terraform.
# The region is configurable via the `aws_region` variable.
# Credentials are sourced from environment variables or the AWS credentials
# file (~/.aws/credentials) — NEVER hardcode access keys here.
#
# Authentication priority (Terraform uses the first one found):
#   1. Environment variables: AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY
#   2. Shared credentials file: ~/.aws/credentials
#   3. EC2 Instance Profile / IAM Role (for running on EC2)
# =============================================================================

terraform {
  # Require Terraform >= 1.5 for stability and latest features
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0" # Use latest AWS provider v5.x
    }
  }

  # OPTIONAL: Enable remote state storage with S3 (uncomment for team use)
  # backend "s3" {
  #   bucket         = "your-terraform-state-bucket"
  #   key            = "devops-automation/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "terraform-locks"
  #   encrypt        = true
  # }
}

# AWS Provider — uses credentials from environment or ~/.aws/credentials
provider "aws" {
  region = var.aws_region

  # Default tags applied to ALL resources created by this provider.
  # NOTE: We avoid using timestamp() here because it causes Terraform to
  # detect changes on every single plan/apply, leading to perpetual drift.
  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "Terraform"
    }
  }
}
