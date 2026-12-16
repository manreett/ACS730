module "web_stack" {
  source = "../modules/web-stack"

  project       = "acs730-fp"
  environment   = "prod"
  owner         = "mkaur910"
  vpc_cidr      = "10.50.0.0/16"
  instance_type = "t3.small"

  public_subnets = {
    a = { cidr_block = "10.50.1.0/24", az_index = 0 }
    b = { cidr_block = "10.50.2.0/24", az_index = 1 }
  }

  create_artifact_bucket = true
}

output "vpc_id" {
  value = module.web_stack.vpc_id
}

output "web_instance_id" {
  value = module.web_stack.web_instance_id
}

output "web_public_ip" {
  value = module.web_stack.web_public_ip
}

output "web_url" {
  value = module.web_stack.web_url
}

output "artifact_bucket" {
  value = module.web_stack.artifact_bucket
}

output "cloudwatch_alarm_name" {
  value = module.web_stack.cloudwatch_alarm_name
}