# The network: a VPC, a public subnet and private subnets, an Internet Gateway, a NAT Gateway and the route tables.

# Looks up the Availability Zones of the region. All subnets go in the first one,
# which is enough for this project.
data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  az = data.aws_availability_zones.available.names[0]
}

# The VPC: the private network that contains everything else.
# DNS support lets the servers resolve hostnames inside the VPC.
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "votingapp-vpc" }
}

# Public subnet (10.0.1.0/24) for the web-server and the NAT Gateway.
# Instances launched here get a public IP automatically.
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, 1)
  availability_zone       = local.az
  map_public_ip_on_launch = true

  tags = { Name = "votingapp-public" }
}

# Private subnet (10.0.11.0/24) for the application tier: the worker-server.
resource "aws_subnet" "private_app" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 11)
  availability_zone = local.az

  tags = { Name = "votingapp-private-app" }
}

# Private subnet (10.0.12.0/24) for the data tier: the data-server.
resource "aws_subnet" "private_data" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 12)
  availability_zone = local.az

  tags = { Name = "votingapp-private-data" }
}

# Internet Gateway: connects the VPC to the internet, in both directions.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "votingapp-igw" }
}

# Elastic IP: a fixed public address for the NAT Gateway.
resource "aws_eip" "nat" {
  domain = "vpc"

  tags = { Name = "votingapp-nat-eip" }
}

# NAT Gateway: lets the private servers reach the internet (apt, NuGet, npm)
# while nothing on the internet can open a connection to them.
resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id

  tags = { Name = "votingapp-nat" }

  depends_on = [aws_internet_gateway.main]
}

# Public route table: traffic leaving the VPC goes through the Internet Gateway.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "votingapp-public-rt" }
}

# Private route table: traffic leaving the VPC goes through the NAT Gateway.
# This route is what makes a subnet private, not its name.
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }

  tags = { Name = "votingapp-private-rt" }
}

# Associations: attach each subnet to its route table.
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private_app" {
  subnet_id      = aws_subnet.private_app.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "private_data" {
  subnet_id      = aws_subnet.private_data.id
  route_table_id = aws_route_table.private.id
}
