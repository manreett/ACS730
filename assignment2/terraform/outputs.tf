output "web_instance_ids" {
  description = "IDs of provisioned web instances."
  value       = aws_instance.web[*].id
}

output "web_public_ips" {
  description = "Public IPv4 addresses of provisioned web instances."
  value       = aws_instance.web[*].public_ip
}

output "web_urls" {
  description = "HTTP URLs for the web instances."
  value       = [for ip in aws_instance.web[*].public_ip : "http://${ip}/"]
}

output "ami_used" {
  description = "AMI ID used to launch the instances."
  value       = nonsensitive(local.effective_ami_id)
}