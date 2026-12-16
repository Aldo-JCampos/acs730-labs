variable "environment" {
  description = "Which environment this copy of the module is for."
  type        = string
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be dev, staging or prod."
  }
}

variable "instance_count" {
  description = "How many web servers to run."
  type        = number
  default     = 1
  validation {
    condition     = var.instance_count >= 1 && var.instance_count <= 3
    error_message = "instance_count must be 1 to 3. The term budget is $50 in total."
  }
}

variable "instance_type" {
  description = "EC2 instance type."
  type        = string
  default     = "t3.micro"
  validation {
    condition     = contains(["t3.micro", "t3.small"], var.instance_type)
    error_message = "Stay small: t3.micro or t3.small."
  }
}

variable "instance_profile" {
  description = "Instance profile the Academy account already provides. Lets Session Manager reach the instance."
  type        = string
  default     = "LabInstanceProfile"
}

variable "cpu_alarm_threshold" {
  description = "Average CPU percent above which the alarm fires."
  type        = number
  default     = 70
}

# ---- Added for the final project. Defaults keep the module behaving like the Assignment 1 original. ----

variable "ami_id" {
  description = "Optional AMI id (the Packer golden AMI). Empty means: latest Amazon Linux 2023."
  type        = string
  default     = ""
}

variable "app_port" {
  description = "The one TCP port the security group opens."
  type        = number
  default     = 80
  validation {
    condition     = var.app_port >= 1 && var.app_port <= 65535
    error_message = "app_port must be a valid TCP port."
  }
}

variable "ingress_cidrs" {
  description = "CIDR blocks allowed to reach app_port."
  type        = list(string)
}

variable "name_prefix" {
  description = "Prefix for resource names. Assignment 1 uses acs730-a1."
  type        = string
  default     = "acs730-a1"
}

variable "lab_tag" {
  description = "Value of the Lab tag."
  type        = string
  default     = "assignment1"
}
