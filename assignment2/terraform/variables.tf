variable "aws_region" {
  description = "AWS region for Assignment 2."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project tag and naming prefix."
  type        = string
  default     = "acs730-a2"
}

variable "owner" {
  description = "Seneca username applied to tags."
  type        = string
  default     = "mkaur910"
}

variable "instance_count" {
  description = "Number of EC2 web servers to launch."
  type        = number
  default     = 1
}

variable "instance_type" {
  description = "EC2 instance type."
  type        = string
  default     = "t3.micro"
}

variable "custom_ami_id" {
  description = "Optional Packer Golden AMI ID. When empty, uses the latest stock Amazon Linux 2023 AMI."
  type        = string
  default     = ""
}