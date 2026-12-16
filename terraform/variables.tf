# DONE FOR YOU: the region. verify-teardown.sh reads it from here, so set it only here.
# Add your own variables below (for example, the address that may SSH in).
variable "region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

# Your public IP. It is the only address allowed to SSH into the web-server.
# The value lives in terraform.tfvars, which is not committed to git.
variable "my_ip_cidr" {
  description = "Public IP allowed to SSH into the web-server, in /32 format (never 0.0.0.0/0)"
  type        = string

  # Safety check: the value must look like an IPv4 address ending in /32 (for example 203.0.113.10/32).
  # regex() compares the value with that pattern, and can() turns the result into true or false.
  # If it is false, Terraform stops before creating anything and shows error_message.
  validation {
    condition     = can(regex("^\\d+\\.\\d+\\.\\d+\\.\\d+/32$", var.my_ip_cidr))
    error_message = "my_ip_cidr must be a single IPv4 address in /32 format, never 0.0.0.0/0."
  }
}

# Address range of the whole private network (VPC). The subnets are carved out of it.
variable "vpc_cidr" {
  description = "CIDR block of the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

# Instance types: each server gets the size it needs, not the same size for all.
# servers.tf reads these values, so a server can be resized here without touching it.
variable "web_instance_type" {
  description = "Instance type of the web-server. Runs vote and result and acts as the SSH jump host"
  type        = string
  default     = "t3.small"
}

variable "worker_instance_type" {
  description = "Instance type of the worker-server. The .NET build requires at least 4 GB of memory"
  type        = string
  default     = "t3.medium"
}

variable "data_instance_type" {
  description = "Instance type of the data-server. Runs Redis (in-memory) and PostgreSQL"
  type        = string
  default     = "t3.small"
}

# Name of the private DNS zone. Each server gets <key>.<zone>, for example data.votingapp.internal.
variable "dns_zone" {
  description = "Name of the Route 53 private hosted zone for the servers"
  type        = string
  default     = "votingapp.internal"
}
