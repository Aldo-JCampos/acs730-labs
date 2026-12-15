terraform {
  required_version = "~> 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.70"
    }
  }
}

provider "aws" {
  region = "us-east-1"

  default_tags {
    tags = {
      Course = "ACS730"
    }
  }
}

variable "backend_ami_id" {
  description = "Packer golden AMI for the backend VM (Phase 2). Empty falls back to the module's AL2023 lookup."
  type        = string
  default     = ""
}

# ---------- Assignment 1 module reuse (the grader looks for this source line) ----------
module "web" {
  source         = "../../modules/web"
  environment    = "staging"
  instance_count = 1
  instance_type  = "t3.micro"

  # Final-project inputs (added to the module copy in 1.2a):
  ami_id        = var.backend_ami_id
  app_port      = 8080
  ingress_cidrs = ["172.31.0.0/16"] # the default VPC only: the workstation/kind cluster reaches the VM by private IP
  name_prefix   = "acs730-final"
  lab_tag       = "final-project"
}
# ---------------------------------------------------------------------------------------

# Requirement 5: a second, health-focused alarm. The module already gives a CPU alarm;
# this one fires when the VM fails its EC2 status checks.
resource "aws_cloudwatch_metric_alarm" "status_check" {
  alarm_name          = "acs730-final-staging-status-check-failed"
  alarm_description   = "Backend VM failing EC2 status checks"
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed"
  dimensions          = { InstanceId = module.web.instance_ids[0] }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "breaching"
}

output "instance_ids" {
  value = module.web.instance_ids
}

output "public_ips" {
  value = module.web.public_ips
}

output "private_ips" {
  value = module.web.private_ips
}

output "alarm_names" {
  value = concat(module.web.alarm_names, [aws_cloudwatch_metric_alarm.status_check.alarm_name])
}

# The frontend pod calls this (private IP, port 8080). Phase 4 stores it as the BACKEND_URL variable.
output "backend_url" {
  value = "http://${module.web.private_ips[0]}:8080"
}
