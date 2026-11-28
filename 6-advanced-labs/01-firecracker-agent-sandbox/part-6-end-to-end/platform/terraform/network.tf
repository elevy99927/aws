# The VPC both hosts live in. The platform owns it; a client root adds its own subnet and associates it with
# this route table (the contract publishes both ids).
data "aws_ec2_instance_type_offerings" "here" {
  location_type = "availability-zone"
  filter {
    name   = "instance-type"
    values = [var.instance_type]
  }
}

locals {
  name = var.deployment
  az   = coalesce(var.availability_zone, try(sort(data.aws_ec2_instance_type_offerings.here.locations)[0], "none"))
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${local.name}-vpc" }

  lifecycle {
    precondition {
      condition     = cidrsubnet(var.subnet_cidr, 0, 0) == var.subnet_cidr && cidrsubnet("${split("/", var.subnet_cidr)[0]}/${split("/", var.vpc_cidr)[1]}", 0, 0) == var.vpc_cidr
      error_message = "subnet_cidr must be inside vpc_cidr."
    }
  }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-igw" }
}

resource "aws_subnet" "platform" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.subnet_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = true # outbound only: no security group lets anything in from the internet
  tags                    = { Name = "${local.name}-public" }

  lifecycle {
    precondition {
      condition     = local.az != "none"
      error_message = "No Availability Zone in ${var.region} offers ${var.instance_type}. Set availability_zone or choose another instance_type."
    }
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.name}-public" }
}

resource "aws_route" "internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "platform" {
  subnet_id      = aws_subnet.platform.id
  route_table_id = aws_route_table.public.id
}
