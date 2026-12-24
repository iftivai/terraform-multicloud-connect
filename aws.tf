resource "aws_vpc" "main" {
  cidr_block           = var.clouds.aws.cidr
  enable_dns_hostnames = true
  tags                 = { Name = "${var.name}-aws" }
}

# use1-az3 has no transit gateway support
data "aws_availability_zones" "available" {
  state            = "available"
  exclude_zone_ids = ["use1-az3"]

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

resource "aws_subnet" "workload" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.clouds.aws.cidr, 8, 1) # 10.10.1.0/24
  availability_zone = data.aws_availability_zones.available.names[0]
  tags              = { Name = "${var.name}-aws-workload" }
}

# transit gateway, not vgw: vgw has no ECMP and re-advertises gcp <-> azure routes
resource "aws_ec2_transit_gateway" "tgw" {
  amazon_side_asn                 = var.clouds.aws.asn
  vpn_ecmp_support                = "enable"
  default_route_table_association = "disable"
  default_route_table_propagation = "disable"
  tags                            = { Name = "${var.name}-tgw" }
}

resource "aws_ec2_transit_gateway_vpc_attachment" "main" {
  transit_gateway_id = aws_ec2_transit_gateway.tgw.id
  vpc_id             = aws_vpc.main.id
  subnet_ids         = [aws_subnet.workload.id]

  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false

  tags = { Name = "${var.name}-tgw-vpc" }
}

# used by the vpc: knows gcp + azure
resource "aws_ec2_transit_gateway_route_table" "vpc" {
  transit_gateway_id = aws_ec2_transit_gateway.tgw.id
  tags               = { Name = "${var.name}-tgw-rt-vpc" }
}

# used by the vpns: knows only the vpc, so aws is never a transit path
resource "aws_ec2_transit_gateway_route_table" "vpn" {
  transit_gateway_id = aws_ec2_transit_gateway.tgw.id
  tags               = { Name = "${var.name}-tgw-rt-vpn" }
}

resource "aws_ec2_transit_gateway_route_table_association" "vpc" {
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.main.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.vpc.id
}

resource "aws_ec2_transit_gateway_route_table_propagation" "vpc_to_vpn" {
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.main.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.vpn.id
}

resource "aws_route_table" "workload" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.name}-aws-rt" }
}

resource "aws_route_table_association" "workload" {
  subnet_id      = aws_subnet.workload.id
  route_table_id = aws_route_table.workload.id
}

resource "aws_route" "to_other_clouds" {
  for_each               = { for name, c in var.clouds : name => c.cidr if name != "aws" }
  route_table_id         = aws_route_table.workload.id
  destination_cidr_block = each.value
  transit_gateway_id     = aws_ec2_transit_gateway.tgw.id
  depends_on             = [aws_ec2_transit_gateway_vpc_attachment.main]
}

resource "aws_security_group" "vm" {
  name   = "${var.name}-aws-vm"
  vpc_id = aws_vpc.main.id

  ingress {
    from_port   = -1
    to_port     = -1
    protocol    = "icmp"
    cidr_blocks = [local.test_ports_cidr]
  }
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [local.test_ports_cidr]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "vm" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.workload.id
  vpc_security_group_ids      = [aws_security_group.vm.id]
  associate_public_ip_address = false
  tags                        = { Name = "${var.name}-aws-vm" }
}

resource "random_id" "bucket" {
  byte_length = 4
}

resource "aws_s3_bucket" "demo" {
  bucket        = "${var.name}-federation-demo-${random_id.bucket.hex}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "demo" {
  bucket                  = aws_s3_bucket.demo.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
