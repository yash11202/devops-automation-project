# =============================================================================
# MAIN TERRAFORM CONFIGURATION
# =============================================================================
# This file defines all infrastructure resources:
#   1. Data source for latest Ubuntu 22.04 AMI (dynamic lookup)
#   2. SSH Key Pair (uploaded from local public key)
#   3. Security Group (SSH + HTTP inbound, all outbound)
#   4. EC2 Instance (Ubuntu 22.04, t2.micro free tier)
#   5. Dynamic Ansible inventory generation (via templatefile)
#   6. Optional Ansible auto-trigger (via null_resource)
#
# Architecture:
#   ┌─────────────────────────────────────────────────────┐
#   │  AWS (Default VPC)                                  │
#   │  ┌───────────────────────────────────────────────┐  │
#   │  │  Security Group (SSH:22 + HTTP:80)            │  │
#   │  │  ┌─────────────────────────────────────────┐  │  │
#   │  │  │  EC2 Instance (Ubuntu 22.04 / t2.micro) │  │  │
#   │  │  │  - Nginx (deployed by Ansible)          │  │  │
#   │  │  │  - Public IP + DNS assigned             │  │  │
#   │  │  └─────────────────────────────────────────┘  │  │
#   │  └───────────────────────────────────────────────┘  │
#   └─────────────────────────────────────────────────────┘
# =============================================================================

# -------------------------------------------------------------------------
# 1. DATA SOURCE: Latest Ubuntu 22.04 LTS AMI
# -------------------------------------------------------------------------
# Instead of hardcoding the AMI ID (which changes per region and over time),
# we dynamically fetch the latest Ubuntu 22.04 AMI from Canonical.
# This ensures we always deploy with the most up-to-date, patched image.
#
# Canonical's AWS Account ID: 099720109477 (official Ubuntu AMI publisher)
# -------------------------------------------------------------------------

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical's official AWS account

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

# -------------------------------------------------------------------------
# DATA SOURCE: Default VPC
# -------------------------------------------------------------------------
# We use the default VPC to avoid the complexity of creating a custom VPC
# for development purposes. For production, consider creating a dedicated
# VPC with private subnets, NAT gateways, and VPC endpoints.
# -------------------------------------------------------------------------

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# -------------------------------------------------------------------------
# 2. SSH KEY PAIR
# -------------------------------------------------------------------------
# Upload the local SSH public key to AWS so EC2 instances can be accessed
# via key-based authentication. The private key stays on your machine.
#
# How it works:
#   1. Terraform reads your local public key file (e.g., ~/.ssh/id_rsa.pub)
#   2. Uploads it to AWS as a named key pair
#   3. When EC2 launches, AWS injects this key into the ubuntu user's
#      ~/.ssh/authorized_keys file
#   4. Your private key (~/.ssh/id_rsa) authenticates SSH sessions
# -------------------------------------------------------------------------

resource "aws_key_pair" "deployer" {
  key_name   = "${var.project_name}-${var.environment}-${var.key_pair_name}"
  public_key = file(var.public_key_path)

  tags = {
    Name = "${var.project_name}-${var.environment}-keypair"
  }

  # Lifecycle rule: if someone manually changes the key in AWS,
  # Terraform will recreate it on the next apply
  lifecycle {
    create_before_destroy = true
  }
}

# -------------------------------------------------------------------------
# 3. SECURITY GROUP
# -------------------------------------------------------------------------
# Controls network traffic to/from the EC2 instance:
#   - Inbound: SSH (22) and HTTP (80) — configurable CIDR ranges
#   - Outbound: All traffic (required for apt updates, pip installs, etc.)
#
# PRODUCTION NOTES:
#   - Restrict SSH access to your specific IP using `allowed_ssh_cidr`
#     Example: "203.0.113.50/32" (your public IP only)
#   - Add HTTPS (443) when enabling Let's Encrypt SSL
#   - Consider using VPC Flow Logs for traffic analysis
# -------------------------------------------------------------------------

resource "aws_security_group" "web_sg" {
  name        = "${var.project_name}-${var.environment}-web-sg"
  description = "Security group for ${var.project_name} web server — allows SSH and HTTP inbound"
  vpc_id      = data.aws_vpc.default.id

  # --- Inbound Rule: SSH (Port 22) ---
  # Required for: Ansible configuration, manual administration
  ingress {
    description = "Allow SSH access from trusted CIDR"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]
  }

  # --- Inbound Rule: HTTP (Port 80) ---
  # Required for: Serving the Nginx website to visitors
  ingress {
    description = "Allow HTTP access"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [var.allowed_http_cidr]
  }

  # --- Inbound Rule: HTTPS (Port 443) ---
  # Required for: SSL/TLS encrypted traffic (when Let's Encrypt is enabled)
  ingress {
    description = "Allow HTTPS access"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.allowed_http_cidr]
  }

  # --- Outbound Rule: Allow ALL ---
  # Required for: apt updates, downloading packages, DNS resolution, NTP sync
  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1" # -1 means all protocols
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-web-sg"
  }

  # Lifecycle rule: create the new SG before destroying the old one
  # This prevents connectivity gaps during updates
  lifecycle {
    create_before_destroy = true
  }
}

# -------------------------------------------------------------------------
# 4. EC2 INSTANCE
# -------------------------------------------------------------------------
# Provisions an Ubuntu 22.04 server using the free tier eligible t2.micro
# instance type. The instance uses:
#   - The dynamically fetched Ubuntu AMI (always latest patched version)
#   - The uploaded SSH key pair for secure access
#   - The web security group for network traffic control
#
# The connection block + remote-exec provisioner ensure SSH is ready
# before Terraform marks the resource as "created". This is critical
# because Ansible will fail if it tries to connect before SSH is up.
#
# Instance Metadata:
#   - Public IP is automatically assigned (associate_public_ip_address)
#   - Root volume is GP3 SSD with encryption enabled
#   - Detailed monitoring is disabled to stay within free tier
# -------------------------------------------------------------------------

resource "aws_instance" "web_server" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.deployer.key_name
  vpc_security_group_ids = [aws_security_group.web_sg.id]

  # Associate a public IP so the instance is reachable from the internet
  associate_public_ip_address = true

  # Root EBS volume configuration
  root_block_device {
    volume_size           = var.root_volume_size # Configurable, default 8 GB
    volume_type           = "gp3"                # Latest gen GP SSD (better IOPS than gp2)
    delete_on_termination = true                 # Clean up volume when instance is destroyed
    encrypted             = true                 # Encrypt root volume at rest for security
  }

  # User data script — runs on FIRST BOOT only
  # Ensures cloud-init finishes and sets hostname for identification
  user_data = <<-EOF
    #!/bin/bash
    # Wait for cloud-init to complete before anything else
    cloud-init status --wait
    # Set a descriptive hostname
    hostnamectl set-hostname ${var.project_name}-${var.environment}-web
  EOF

  # Tags for identification, cost tracking, and automation
  tags = {
    Name        = "${var.project_name}-${var.environment}-web-server"
    Role        = "webserver"
    OS          = "Ubuntu 22.04 LTS"
    AutoStop    = "true" # Useful for Lambda-based auto-stop to save costs
  }

  # -----------------------------------------------------------------------
  # PROVISIONER: Wait for SSH to become available
  # -----------------------------------------------------------------------
  # This ensures the EC2 instance is fully booted and SSH is accepting
  # connections before Terraform marks the resource as "created".
  # Without this, the Ansible provisioner may fail if run immediately.
  #
  # Connection details:
  #   - type: SSH (default for Linux instances)
  #   - user: ubuntu (default admin user on Ubuntu AMIs)
  #   - private_key: Your local private key for authentication
  #   - timeout: 5 minutes (generous to handle slow boot scenarios)
  # -----------------------------------------------------------------------

  connection {
    type        = "ssh"
    user        = var.ansible_user
    private_key = file(var.private_key_path)
    host        = self.public_ip
    timeout     = "5m"
  }

  provisioner "remote-exec" {
    inline = [
      "echo '✅ SSH connection established — instance is ready!'",
      "cloud-init status --wait > /dev/null 2>&1 || true",
      "echo '✅ Cloud-init complete — system fully initialized!'"
    ]
  }

  # Prevent instance from being destroyed and recreated for minor changes
  lifecycle {
    ignore_changes = [user_data] # Don't recreate if user_data changes slightly
  }
}

# -------------------------------------------------------------------------
# 5. AUTO-GENERATE ANSIBLE INVENTORY
# -------------------------------------------------------------------------
# After the EC2 instance is provisioned, automatically create an Ansible
# inventory file with the instance's public IP and SSH configuration.
# This bridges the gap between Terraform (provisioning) and Ansible
# (configuration management) seamlessly.
#
# The inventory is written to: ../ansible/inventory.ini
# Format:
#   [web]
#   <public-ip> ansible_user=ubuntu ansible_ssh_private_key_file=~/.ssh/id_rsa
#
# This can be toggled off via: generate_ansible_inventory = false
# -------------------------------------------------------------------------

resource "local_file" "ansible_inventory" {
  count = var.generate_ansible_inventory ? 1 : 0

  content = templatefile("${path.module}/templates/inventory.tftpl", {
    public_ip        = aws_instance.web_server.public_ip
    ansible_user     = var.ansible_user
    private_key_path = var.private_key_path
  })

  filename        = "${path.module}/../ansible/inventory.ini"
  file_permission = "0644"

  # Ensure inventory is only generated after the EC2 instance is ready
  depends_on = [aws_instance.web_server]
}

# -------------------------------------------------------------------------
# 6. (BONUS) TRIGGER ANSIBLE AUTOMATICALLY AFTER PROVISIONING
# -------------------------------------------------------------------------
# This null_resource runs Ansible automatically once Terraform finishes
# provisioning and the inventory file is generated. It:
#   1. Waits 30 seconds for cloud-init to finalize
#   2. Runs the Ansible playbook with host key checking disabled
#
# The trigger ensures Ansible re-runs when the EC2 instance changes
# (e.g., new instance ID means the old one was replaced).
#
# NOTE: This runs on the machine executing Terraform (your local machine
# or CI/CD runner), NOT on the EC2 instance. Ansible must be installed
# locally for this to work.
# -------------------------------------------------------------------------

resource "null_resource" "run_ansible" {
  count = var.generate_ansible_inventory ? 1 : 0

  # Re-run Ansible if the EC2 instance changes (new instance = new IP)
  triggers = {
    instance_id = aws_instance.web_server.id
  }

  provisioner "local-exec" {
    command = <<-EOT
      echo "⏳ Waiting 30 seconds for instance to fully initialize..."
      sleep 30
      echo "🚀 Running Ansible playbook..."
      cd ${path.module}/../ansible && \
      ANSIBLE_HOST_KEY_CHECKING=False \
      ansible-playbook -i inventory.ini playbook.yml
    EOT
  }

  depends_on = [local_file.ansible_inventory]
}
