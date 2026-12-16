# The three servers. Tag Name them web-server, worker-server and data-server so the whole class talks about the same machines.

# Finds the latest official Ubuntu 24.04 LTS image published by Canonical
# (owner 099720109477), so the AMI ID never has to be typed by hand.
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# One entry per server: only what is different between them.
# The map key (web, worker, data) becomes the instance address in Terraform,
# for example aws_instance.server["data"], and the DNS name data.votingapp.internal.
locals {
  servers = {
    # Public subnet with a public IP: runs vote and result, and is the SSH jump host.
    web = {
      name          = "web-server"
      instance_type = var.web_instance_type
      subnet_id     = aws_subnet.public.id
      sg_id         = aws_security_group.web.id
      public_ip     = true
      disk_gb       = 10
    }
    # Private app subnet: runs the .NET worker. 20 GB because the .NET SDK and the build need room.
    worker = {
      name          = "worker-server"
      instance_type = var.worker_instance_type
      subnet_id     = aws_subnet.private_app.id
      sg_id         = aws_security_group.worker.id
      public_ip     = false
      disk_gb       = 20
    }
    # Private data subnet: runs Redis and PostgreSQL.
    data = {
      name          = "data-server"
      instance_type = var.data_instance_type
      subnet_id     = aws_subnet.private_data.id
      sg_id         = aws_security_group.data.id
      public_ip     = false
      disk_gb       = 10
    }
  }
}

# The three servers from one block: for_each creates one instance per entry of local.servers,
# and each.key / each.value read the entry being created.
resource "aws_instance" "server" {
  for_each = local.servers

  ami                         = data.aws_ami.ubuntu.id
  instance_type               = each.value.instance_type
  subnet_id                   = each.value.subnet_id
  vpc_security_group_ids      = [each.value.sg_id]
  key_name                    = aws_key_pair.main.key_name
  associate_public_ip_address = each.value.public_ip

  # IMDSv2 required: the instance metadata service only answers requests with a session token.
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  # Encrypted gp3 disk, sized per server.
  root_block_device {
    volume_size = each.value.disk_gb
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = each.value.name }

  # Waits for the routes through the NAT Gateway, so the private servers have internet access on first boot.
  # depends_on cannot change per instance, so the web-server waits too (a few seconds at most).
  depends_on = [
    aws_route_table_association.private_app,
    aws_route_table_association.private_data,
  ]
}
