# The firewall: one security group per machine (web-server, worker-server, data-server).
# Rules between servers reference other security groups, never CIDR blocks.
# Each rule is its own resource, so every rule has its own description.

# ---------- web-server ----------

# Security group of the web-server: public entry point and SSH jump host.
resource "aws_security_group" "web" {
  name        = "votingapp-web-sg"
  description = "web-server: vote (80), result (8080), SSH from my IP only"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "votingapp-web-sg" }
}

# Port 80: the vote page, open to everyone.
resource "aws_vpc_security_group_ingress_rule" "web_http" {
  security_group_id = aws_security_group.web.id
  description       = "vote from anywhere"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

# Port 8080: the result page, open to everyone.
resource "aws_vpc_security_group_ingress_rule" "web_result" {
  security_group_id = aws_security_group.web.id
  description       = "result from anywhere"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 8080
  to_port           = 8080
}

# Port 22: SSH only from my own IP (var.my_ip_cidr).
resource "aws_vpc_security_group_ingress_rule" "web_ssh" {
  security_group_id = aws_security_group.web.id
  description       = "SSH from my IP only"
  cidr_ipv4         = var.my_ip_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

# ---------- worker-server ----------

# Security group of the worker-server. Nothing connects to the worker:
# it only opens connections to the data-server, so it accepts SSH only.
resource "aws_security_group" "worker" {
  name        = "votingapp-worker-sg"
  description = "worker-server: nothing except SSH from the jump host"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "votingapp-worker-sg" }
}

# Port 22: SSH only from servers in the web-server security group (the jump host).
resource "aws_vpc_security_group_ingress_rule" "worker_ssh" {
  security_group_id            = aws_security_group.worker.id
  description                  = "SSH from the jump host (web-server)"
  referenced_security_group_id = aws_security_group.web.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

# ---------- data-server ----------

# Security group of the data-server: Redis and PostgreSQL for web and worker only.
resource "aws_security_group" "data" {
  name        = "votingapp-data-sg"
  description = "data-server: Redis and PostgreSQL from web and worker, SSH from the jump host"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "votingapp-data-sg" }
}

# Port 6379: Redis from the web-server (vote writes votes).
resource "aws_vpc_security_group_ingress_rule" "data_redis_from_web" {
  security_group_id            = aws_security_group.data.id
  description                  = "Redis from web-server (vote)"
  referenced_security_group_id = aws_security_group.web.id
  ip_protocol                  = "tcp"
  from_port                    = 6379
  to_port                      = 6379
}

# Port 6379: Redis from the worker-server (worker reads votes).
resource "aws_vpc_security_group_ingress_rule" "data_redis_from_worker" {
  security_group_id            = aws_security_group.data.id
  description                  = "Redis from worker-server"
  referenced_security_group_id = aws_security_group.worker.id
  ip_protocol                  = "tcp"
  from_port                    = 6379
  to_port                      = 6379
}

# Port 5432: PostgreSQL from the web-server (result reads totals).
resource "aws_vpc_security_group_ingress_rule" "data_pg_from_web" {
  security_group_id            = aws_security_group.data.id
  description                  = "PostgreSQL from web-server (result)"
  referenced_security_group_id = aws_security_group.web.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

# Port 5432: PostgreSQL from the worker-server (worker writes votes).
resource "aws_vpc_security_group_ingress_rule" "data_pg_from_worker" {
  security_group_id            = aws_security_group.data.id
  description                  = "PostgreSQL from worker-server"
  referenced_security_group_id = aws_security_group.worker.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

# Port 22: SSH only from the jump host.
resource "aws_vpc_security_group_ingress_rule" "data_ssh" {
  security_group_id            = aws_security_group.data.id
  description                  = "SSH from the jump host (web-server)"
  referenced_security_group_id = aws_security_group.web.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

# ---------- outbound ----------

# All three servers may open outbound connections (package installs, updates).
# for_each creates one rule per security group from this map.
resource "aws_vpc_security_group_egress_rule" "all_out" {
  for_each = {
    web    = aws_security_group.web.id
    worker = aws_security_group.worker.id
    data   = aws_security_group.data.id
  }

  security_group_id = each.value
  description       = "All outbound traffic"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
