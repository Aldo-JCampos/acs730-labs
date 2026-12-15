# ACS730 final practice -- supporting AWS infrastructure for the deployed app.
#
# This configuration is VALID Terraform. `terraform validate` passes. That is
# the point: Terraform has no opinion about who can reach your instances.

terraform {
  required_version = "~> 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

variable "aws_region" {
  description = "Region this configuration targets."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Short project name, used as a prefix for every resource name."
  type        = string
  default     = "acs730-final"
}

variable "vpc_cidr" {
  description = "CIDR block for the application VPC."
  type        = string
  default     = "10.40.0.0/16"
}

variable "app_port" {
  description = "TCP port the application container listens on."
  type        = number
  default     = 8000
}

variable "allowed_cidr" {
  description = "CIDR allowed to reach the NodePort."
  type        = string

  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0)) && var.allowed_cidr != "0.0.0.0/0"
    error_message = "allowed_cidr must be a valid CIDR and must not be 0.0.0.0/0."
  }
}

locals {
  common_tags = {
    Project   = var.project
    ManagedBy = "terraform"
  }
}

resource "aws_vpc" "app" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.common_tags, {
    Name = "${var.project}-vpc"
  })
}

resource "aws_subnet" "app" {
  vpc_id            = aws_vpc.app.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 1)
  availability_zone = "${var.aws_region}a"

  tags = merge(local.common_tags, {
    Name = "${var.project}-app"
  })
}

# Written in a hurry by somebody who wanted the demo to work.
resource "aws_security_group" "app" {
  name        = "${var.project}-app"
  description = "Application node access"
  vpc_id      = aws_vpc.app.id

  ingress {
    description = "NodePort from the allowed CIDR only"
    from_port   = 30080
    to_port     = 30080
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }

  egress {
    description = "Package and registry traffic within the VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = merge(local.common_tags, {
    Name = "${var.project}-app"
  })
}

output "vpc_id" {
  description = "ID of the application VPC."
  value       = aws_vpc.app.id
}

output "app_security_group_id" {
  description = "ID of the application security group."
  value       = aws_security_group.app.id
}
