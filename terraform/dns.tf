# Private DNS: a Route 53 zone that exists only inside the VPC.
# The services find each other by name (data.votingapp.internal) instead of by an IP
# that changes on every apply. Terraform updates the records whenever a server is rebuilt.

# The private hosted zone, attached to the VPC. Nothing outside the VPC can resolve it.
resource "aws_route53_zone" "internal" {
  name    = var.dns_zone
  comment = "Private names of the voting app servers"

  vpc {
    vpc_id = aws_vpc.main.id
  }

  tags = { Name = "votingapp-internal-zone" }
}

# One A record per server (web, worker, data), pointing to its private IP.
# for_each over the servers creates web.<zone>, worker.<zone> and data.<zone>.
resource "aws_route53_record" "server" {
  for_each = aws_instance.server

  zone_id = aws_route53_zone.internal.zone_id
  name    = "${each.key}.${var.dns_zone}"
  type    = "A"
  ttl     = 60
  records = [each.value.private_ip]
}
