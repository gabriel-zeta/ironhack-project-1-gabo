# Outputs: whatever you need to reach and use your servers (the public address, the private addresses, the two URLs...).

# Public IP of the web-server. Used to open the apps and as the SSH jump host.
output "web_public_ip" {
  description = "Public IP of the web-server (also the SSH jump host)"
  value       = aws_instance.server["web"].public_ip
}

# Private IPs of the three servers. Used by ssh_config and deploy.sh.
output "web_private_ip" {
  description = "Private IP of the web-server"
  value       = aws_instance.server["web"].private_ip
}

output "worker_private_ip" {
  description = "Private IP of the worker-server"
  value       = aws_instance.server["worker"].private_ip
}

output "data_private_ip" {
  description = "Private IP of the data-server (Redis and PostgreSQL listen on it)"
  value       = aws_instance.server["data"].private_ip
}

# Private DNS names of the three servers, for the services' environment files.
output "server_dns_names" {
  description = "Private DNS name of each server in the Route 53 private zone"
  value       = { for key, record in aws_route53_record.server : key => record.fqdn }
}

# DNS name of the data-server alone, easy to read from a script with `terraform output -raw`.
output "data_dns_name" {
  description = "Private DNS name of the data-server (Redis and PostgreSQL)"
  value       = aws_route53_record.server["data"].fqdn
}

# Subnet ranges allowed in PostgreSQL's pg_hba.conf (result on web, worker on worker).
output "public_subnet_cidr" {
  description = "CIDR block of the public subnet (web-server)"
  value       = aws_subnet.public.cidr_block
}

output "private_app_subnet_cidr" {
  description = "CIDR block of the private app subnet (worker-server)"
  value       = aws_subnet.private_app.cidr_block
}

# Ready-to-open URLs of the two web apps.
output "vote_url" {
  description = "URL of the vote page"
  value       = "http://${aws_instance.server["web"].public_ip}"
}

output "result_url" {
  description = "URL of the result page"
  value       = "http://${aws_instance.server["web"].public_ip}:8080"
}

# Public IP the private servers use to reach the internet through the NAT Gateway.
output "nat_public_ip" {
  description = "Public IP of the NAT Gateway"
  value       = aws_eip.nat.public_ip
}
