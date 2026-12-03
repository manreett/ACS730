data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  effective_ami_id = var.custom_ami_id != "" ? var.custom_ami_id : data.aws_ssm_parameter.al2023.value
  common_tags = {
    Project   = var.project
    Owner     = var.owner
    ManagedBy = "terraform"
  }
}

resource "aws_security_group" "web" {
  name        = "${var.project}-web-sg"
  description = "ACS730 Assignment 2 web tier - HTTP 80 only, zero inbound SSH"

  ingress {
    description = "HTTP inbound"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All outbound (required for SSM Agent and dnf)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, {
    Name = "${var.project}-web-sg"
  })
}

resource "aws_instance" "web" {
  count                  = var.instance_count
  ami                    = local.effective_ami_id
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = "LabInstanceProfile"

  tags = merge(local.common_tags, {
    Name = "${var.project}-web-${count.index}"
    Role = "web"
  })
}