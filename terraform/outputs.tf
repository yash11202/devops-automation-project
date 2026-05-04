# =============================================================================
# TERRAFORM OUTPUTS
# =============================================================================
# These outputs display critical information after `terraform apply` completes.
# They serve three purposes:
#   1. Display useful info to the operator in the terminal
#   2. Feed data to integration scripts (inventory generators, deploy scripts)
#   3. Enable other Terraform configurations to reference this state (remote)
#
# Usage:
#   terraform output                      → Show all outputs
#   terraform output instance_public_ip   → Get just the IP
#   terraform output -raw instance_public_ip → Get raw value (no quotes)
#   terraform output -json                → Get all outputs as JSON
# =============================================================================

# ----------------------------- EC2 Instance Outputs --------------------------

output "instance_id" {
  description = "The unique ID of the EC2 instance"
  value       = aws_instance.web_server.id
}

output "instance_public_ip" {
  description = "The public IPv4 address of the EC2 instance (used by Ansible and for web access)"
  value       = aws_instance.web_server.public_ip
}

output "instance_public_dns" {
  description = "The public DNS hostname of the EC2 instance"
  value       = aws_instance.web_server.public_dns
}

output "instance_private_ip" {
  description = "The private IP address within the VPC (for internal communication)"
  value       = aws_instance.web_server.private_ip
}

output "instance_availability_zone" {
  description = "The availability zone where the instance was launched"
  value       = aws_instance.web_server.availability_zone
}

# ----------------------------- AMI Information --------------------------------

output "ami_id" {
  description = "The AMI ID used for the EC2 instance (Ubuntu 22.04)"
  value       = data.aws_ami.ubuntu.id
}

output "ami_name" {
  description = "The full name of the AMI used (includes version and date)"
  value       = data.aws_ami.ubuntu.name
}

# ----------------------------- Networking -------------------------------------

output "vpc_id" {
  description = "The ID of the VPC where resources are deployed"
  value       = data.aws_vpc.default.id
}

output "security_group_id" {
  description = "The ID of the web server security group"
  value       = aws_security_group.web_sg.id
}

output "security_group_name" {
  description = "The name of the web server security group"
  value       = aws_security_group.web_sg.name
}

# ----------------------------- Connection Information -------------------------

output "ssh_command" {
  description = "Ready-to-use SSH command to connect to the instance"
  value       = "ssh -i ${var.private_key_path} ${var.ansible_user}@${aws_instance.web_server.public_ip}"
}

output "website_url" {
  description = "URL to access the deployed website in a browser"
  value       = "http://${aws_instance.web_server.public_ip}"
}

output "curl_test_command" {
  description = "Curl command to verify the website is serving content"
  value       = "curl http://${aws_instance.web_server.public_ip}"
}

# ----------------------------- Ansible Integration ----------------------------

output "ansible_inventory_path" {
  description = "Path to the auto-generated Ansible inventory file"
  value       = var.generate_ansible_inventory ? "${path.module}/../ansible/inventory.ini" : "Not generated — set generate_ansible_inventory = true"
}

output "ansible_playbook_command" {
  description = "Command to manually run the Ansible playbook"
  value       = "cd ../ansible && ansible-playbook -i inventory.ini playbook.yml"
}

# ----------------------------- Cost & Resource Summary ------------------------

output "deployment_summary" {
  description = "Summary of all deployed resources"
  value = {
    project     = var.project_name
    environment = var.environment
    region      = var.aws_region
    instance = {
      id        = aws_instance.web_server.id
      type      = var.instance_type
      public_ip = aws_instance.web_server.public_ip
      ami       = data.aws_ami.ubuntu.name
    }
    access = {
      website = "http://${aws_instance.web_server.public_ip}"
      ssh     = "ssh -i ${var.private_key_path} ${var.ansible_user}@${aws_instance.web_server.public_ip}"
    }
  }
}
