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

# web-server: in the public subnet with a public IP.
# Runs vote and result, and is the SSH jump host to the private servers.
resource "aws_instance" "web" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.web_instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.web.id]
  key_name                    = aws_key_pair.main.key_name
  associate_public_ip_address = true

  # IMDSv2 required: the instance metadata service only answers requests with a session token.
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  # Encrypted 10 GB gp3 disk.
  root_block_device {
    volume_size = 10
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "web-server" }
}

# worker-server: in the private app subnet, no public IP.
# Runs the .NET worker that moves votes from Redis to PostgreSQL.
resource "aws_instance" "worker" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.worker_instance_type
  subnet_id                   = aws_subnet.private_app.id
  vpc_security_group_ids      = [aws_security_group.worker.id]
  key_name                    = aws_key_pair.main.key_name
  associate_public_ip_address = false

  # IMDSv2 required.
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  # 20 GB disk: the .NET SDK and the build need more than the default 8 GB.
  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "worker-server" }

  # Waits for the route through the NAT Gateway, so the server has internet access on first boot.
  depends_on = [aws_route_table_association.private_app]
}

# data-server: in the private data subnet, no public IP.
# Runs Redis and PostgreSQL.
resource "aws_instance" "data" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.data_instance_type
  subnet_id                   = aws_subnet.private_data.id
  vpc_security_group_ids      = [aws_security_group.data.id]
  key_name                    = aws_key_pair.main.key_name
  associate_public_ip_address = false

  # IMDSv2 required.
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  # Encrypted 10 GB gp3 disk.
  root_block_device {
    volume_size = 10
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "data-server" }

  # Waits for the route through the NAT Gateway, so the server has internet access on first boot.
  depends_on = [aws_route_table_association.private_data]
}
