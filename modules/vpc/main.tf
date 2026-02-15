# ----------------------------------------
# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc
# cidr_block is a required argument
# enable_dns_support and enable_dns_hostnames are best practice to enable service discovery and easier usage of internal DNS (e.g., for Kubernetes service names).
# var.name is used to keep tags consistent across all resources.
# ----------------------------------------


resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.name}-vpc"
  }
}

# ----------------------------------------
# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/internet_gateway
# Internet gateways allow public subnets to access the internet.
# The vpc_id is dynamically referencing the previously defined aws_vpc.this.id.
# ----------------------------------------

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name}-igw"
  }
}

# ----------------------------------------
# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/subnet
# ----------------------------------------

resource "aws_subnet" "public" {
  for_each = var.public_subnets

  vpc_id                  = aws_vpc.this.id
  cidr_block              = each.value
  availability_zone       = each.key
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.name}-public-${each.key}"
  }
}

resource "aws_subnet" "private" {
  for_each = var.private_subnets

  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value
  availability_zone = each.key

  tags = {
    Name = "${var.name}-private-${each.key}"
  }
}

# ----------------------------------------
# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/nat_gateway
# NAT gateway sits in a public subnet to let private subnets access the internet.
# ----------------------------------------


resource "aws_nat_gateway" "this" {
  allocation_id = aws_eip.nat.id
  subnet_id     = values(aws_subnet.public)[0].id

  tags = {
    Name = "${var.name}-nat"
  }
}

# ----------------------------------------
# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eip
# Needed to assign a static public IP to the NAT gateway.
# ----------------------------------------


resource "aws_eip" "nat" {
  domain = "vpc"
}

# ----------------------------------------
# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table
# Public route table — routes all external traffic through internet gateway.
# ----------------------------------------

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = {
    Name = "${var.name}-public-rt"
  }
}

# ----------------------------------------
# https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table_association
# Associates each public subnet with the public route table.
# ----------------------------------------

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}
