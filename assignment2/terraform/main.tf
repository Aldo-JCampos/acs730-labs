terraform {
  required_version = ">= 1.10.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
  }

  # Remote state, so the pipeline and your workstation see the SAME
  # resources and "terraform destroy" from the workstation can clean up
  # what the pipeline created.
  backend "s3" {
    bucket       = "acs730-tfstate-615313524491"
    key          = "assignment2/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.aws_region
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "instance_count" {
  description = "Web servers configured by Ansible. Two proves the inventory is dynamic."
  type        = number
  default     = 2
}

variable "golden_ami_id" {
  description = "Set to an AMI id to launch ONE instance from the golden AMI. Empty = none."
  type        = string
  default     = ""
}

# The AL2023 AMI id changes whenever Amazon rebuilds the image.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_security_group" "web" {
  name        = "acs730-assignment2-sg"
  description = "ACS730 Assignment 2 web servers - port 80 in, nothing else"

  # There is deliberately NO port 22 rule. Ansible arrives over SSM,
  # which is an outbound connection from the instance.

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "acs730-assignment2-sg", Project = "acs730", Lab = "assignment2" }
}

# Path 1: bare AL2023 instances. Ansible configures them AFTER boot.
resource "aws_instance" "web" {
  count                  = var.instance_count
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = "t3.micro"
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = "LabInstanceProfile"

  # THE CONTRACT with the dynamic inventory: Lab=assignment2, Role=web.
  tags = {
    Name    = "acs730-assignment2-web-${count.index}"
    Project = "acs730"
    Lab     = "assignment2"
    Role    = "web"
  }
}

# Path 2: ONE instance from the golden AMI. Different Lab tag on purpose,
# so the dynamic inventory (which filters on Lab=assignment2) never
# touches it - nothing should need configuring on this one.
resource "aws_instance" "golden" {
  count                  = var.golden_ami_id == "" ? 0 : 1
  ami                    = var.golden_ami_id
  instance_type          = "t3.micro"
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = "LabInstanceProfile"

  tags = {
    Name    = "acs730-assignment2-golden"
    Project = "acs730"
    Lab     = "assignment2-golden"
    Role    = "web"
  }
}

output "web_public_ips" {
  value = aws_instance.web[*].public_ip
}

output "security_group_id" {
  value = aws_security_group.web.id
}

output "golden_public_ip" {
  value = aws_instance.golden[*].public_ip
}
