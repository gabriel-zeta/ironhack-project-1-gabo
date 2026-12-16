# Outputs: whatever you need to reach and use your servers (the public address, the private addresses, the two URLs...).

# Public IP of the web-server. Used to open the apps and as the SSH jump host.
output "web_public_ip" {
  description = "Public IP of the web-server (also the SSH jump host)"
  value       = aws_instance.server["web"].public_ip
}

# Private IPs of the three servers. Used by ssh_config, deploy.sh and the services' environment variables.
output "web_private_ip" {
  description = "Private IP of the web-server"
  value       = aws_instance.server["web"].private_ip
}

output "worker_private_ip" {
  description = "Private IP of the worker-server"
  value       = aws_instance.server["worker"].private_ip
}

output "data_private_ip" {
  description = "Private IP of the data-server (Redis 6379, PostgreSQL 5432)"
  value       = aws_instance.server["data"].private_ip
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
