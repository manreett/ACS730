packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = "~> 1.3"
    }
  }
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "project" {
  type    = string
  default = "acs730-a2"
}

variable "owner" {
  type    = string
  default = "mkaur910"
}

source "amazon-ebs" "al2023_nginx" {
  region                  = var.aws_region
  instance_type           = "t3.micro"
  ssh_username            = "ec2-user"
  ssh_interface           = "session_manager"
  communicator            = "ssh"
  iam_instance_profile    = "LabInstanceProfile"
  associate_public_ip_address = true

  source_ami_filter {
    filters = {
      name                = "al2023-ami-2023.*-kernel-6.1-x86_64"
      root-device-type    = "ebs"
      virtualization-type = "hvm"
    }
    most_recent = true
    owners      = ["amazon"]
  }

  ami_name        = "${var.project}-golden-nginx-{{timestamp}}"
  ami_description = "ACS730 Assignment 2 Pre-Baked Nginx Golden AMI"

  tags = {
    Name      = "${var.project}-golden-nginx"
    Project   = var.project
    Owner     = var.owner
    ManagedBy = "packer"
  }
}

build {
  name    = "acs730-golden-ami"
  sources = ["source.amazon-ebs.al2023_nginx"]

  provisioner "shell" {
    inline = [
      "sudo dnf -y update",
      "sudo dnf -y install nginx",
      "sudo mkdir -p /usr/share/nginx/html",
      "echo '<h1>ACS730 Assignment 2 - Pre-Baked Packer Golden AMI</h1>' | sudo tee /usr/share/nginx/html/index.html",
      "sudo chmod 0644 /usr/share/nginx/html/index.html",
      "sudo systemctl enable nginx",
      "sudo systemctl start nginx"
    ]
  }
}