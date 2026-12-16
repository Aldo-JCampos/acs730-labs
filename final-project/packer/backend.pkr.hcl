packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = "~> 1.3"
    }
    ansible = {
      source  = "github.com/hashicorp/ansible"
      version = "~> 1.1"
    }
  }
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "ami_name_prefix" {
  type    = string
  default = "acs730-final-backend"
}

variable "playbook_file" {
  type    = string
  default = "../ansible/site.yml"
}

locals {
  stamp = formatdate("YYYYMMDD-hhmmss", timestamp())
}

source "amazon-ebs" "backend" {
  region        = var.aws_region
  instance_type = var.instance_type
  ssh_username  = "ec2-user"
  ami_name      = "${var.ami_name_prefix}-${local.stamp}"

  # Packer's throwaway build instance gets a temporary security group.
  # By default that opens port 22 to 0.0.0.0/0. This restricts it to the
  # public IP of THIS workstation (/32). The key pair is temporary too.
  temporary_security_group_source_public_ip = true

  source_ami_filter {
    filters = {
      name                = "al2023-ami-2023.*-kernel-6.1-x86_64"
      virtualization-type = "hvm"
      root-device-type    = "ebs"
    }
    owners      = ["amazon"]
    most_recent = true
  }

  tags = {
    Name    = "${var.ami_name_prefix}-${local.stamp}"
    Project = "acs730"
    Lab     = "final-project"
    Role    = "backend"
  }
}

build {
  name    = "golden-backend"
  sources = ["source.amazon-ebs.backend"]

  # Run 1: applies the configuration.
  provisioner "ansible" {
    playbook_file = "${path.root}/${var.playbook_file}"
    user          = "ec2-user"
    use_proxy     = false

    ansible_env_vars = ["ANSIBLE_HOST_KEY_CHECKING=False"]

    extra_arguments = [
      "--scp-extra-args", "'-O'",
      "--extra-vars", "build_tag=golden-ami"
    ]
  }

  # Run 2: the SAME playbook again. Its PLAY RECAP must read changed=0 (idempotence proof).
  provisioner "ansible" {
    playbook_file = "${path.root}/${var.playbook_file}"
    user          = "ec2-user"
    use_proxy     = false

    ansible_env_vars = ["ANSIBLE_HOST_KEY_CHECKING=False"]

    extra_arguments = [
      "--scp-extra-args", "'-O'",
      "--extra-vars", "build_tag=golden-ami"
    ]
  }

  post-processor "manifest" {
    output = "manifest.json"
  }
}
