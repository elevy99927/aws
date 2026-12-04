# A subnet of this root's own, inside the platform's VPC, using the platform's route table (internet gateway).
data "aws_ec2_instance_type_offerings" "here" {
  location_type = "availability-zone"
  filter {
    name   = "instance-type"
    values = [var.instance_type]
  }
}

data "aws_vpc" "platform" {
  id = local.platform["vpc-id"]
}

locals {
  name = var.deployment
  az   = coalesce(var.availability_zone, try(sort(data.aws_ec2_instance_type_offerings.here.locations)[0], "none"))
}

resource "aws_subnet" "sandbox" {
  vpc_id                  = data.aws_vpc.platform.id
  cidr_block              = var.subnet_cidr
  availability_zone       = local.az
  map_public_ip_on_launch = true # outbound only: the host's security group lets nothing in
  tags                    = { Name = "${local.name}-public" }

  lifecycle {
    precondition {
      condition     = local.az != "none"
      error_message = "No Availability Zone in ${var.region} offers ${var.instance_type}. Set availability_zone or choose another instance_type."
    }
    precondition {
      condition     = cidrsubnet("${split("/", var.subnet_cidr)[0]}/${split("/", data.aws_vpc.platform.cidr_block)[1]}", 0, 0) == data.aws_vpc.platform.cidr_block
      error_message = "subnet_cidr ${var.subnet_cidr} is not inside the platform's VPC ${data.aws_vpc.platform.cidr_block}."
    }
  }
}

# An explicit association: without it the subnet would use the VPC's main route table, which has no route out.
resource "aws_route_table_association" "sandbox" {
  subnet_id      = aws_subnet.sandbox.id
  route_table_id = local.platform["route-table-id"]
}
