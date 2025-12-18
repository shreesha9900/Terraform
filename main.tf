terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

variable "aws_access_key" {
  description = "AWS Access Key"
  type        = string
  sensitive   = true
}

variable "aws_secret_key" {
  description = "AWS Secret Access Key"
  type        = string
  sensitive   = true
}

variable "region" {
  description = "AWS region"
  type        = string
}

variable "key_name" {
  description = "The AWS Key Pair name to use or create"
  type        = string
  default     = "my-key"
}

provider "aws" {
  region     = var.region
  access_key = var.aws_access_key
  secret_key = var.aws_secret_key
}

data "external" "vms_config" {
  program = ["powershell", "-File", "${path.module}/parse_aws_servers_csv.ps1"]
}

data "external" "existing_networks" {
  program = ["powershell", "-File", "${path.module}/get_existing_vpcs_subnets.ps1"]
}

data "external" "keypair_check" {
  program = ["powershell", "-File", "${path.module}/check_keypair_exists.ps1"]
  query = {
    key_name = var.key_name
    region   = var.region
  }
}

resource "tls_private_key" "example" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "generate" {
  count      = local.keypair_exists ? 0 : 1
  key_name   = var.key_name
  public_key = tls_private_key.example.public_key_openssh
}

locals {
  keypair_exists = (
    length(trimspace(try(data.external.keypair_check.result.exists, ""))) > 0 &&
    lower(trimspace(data.external.keypair_check.result.exists)) == "true"
  )

  vms               = jsondecode(data.external.vms_config.result.vms)
  existing_vpcs     = jsondecode(data.external.existing_networks.result.vpcs)
  existing_subnets  = jsondecode(data.external.existing_networks.result.subnets)

  vpc_ids = merge(local.existing_vpcs, { for k, v in aws_vpc.new : k => v.id })
  subnet_ids = merge(local.existing_subnets, { for k, v in aws_subnet.new : k => v.id })

  unique_vpc_names    = distinct([for vm in values(local.vms) : vm.vpc_name])
  unique_subnet_names = distinct([for vm in values(local.vms) : vm.subnet_name])

  vpcs_to_create    = [for name in local.unique_vpc_names : name if !(contains(keys(local.existing_vpcs), name))]
  subnets_to_create = [for name in local.unique_subnet_names : name if !(contains(keys(local.existing_subnets), name))]

  key_name_to_use = local.keypair_exists ? var.key_name : (
    length(aws_key_pair.generate) > 0 ? aws_key_pair.generate[0].key_name : ""
  )
}

resource "aws_vpc" "new" {
  for_each = toset(local.vpcs_to_create)

  cidr_block = lookup(
    { for vm in values(local.vms) : vm.vpc_name => vm.vpc_cidr... },
    each.key,
    ["10.0.0.0/16"]
  )[0]

  tags = {
    Name = each.key
  }
}

resource "aws_subnet" "new" {
  for_each = toset(local.subnets_to_create)

  vpc_id = lookup(
    local.vpc_ids,
    lookup({ for vm in values(local.vms) : vm.subnet_name => vm.vpc_name... }, each.key, [""])[0],
    ""
  )

  cidr_block = lookup(
    { for vm in values(local.vms) : vm.subnet_name => vm.subnet_cidr... },
    each.key,
    ["10.0.0.0/24"]
  )[0]

  availability_zone = "${var.region}a"

  tags = {
    Name = each.key
  }
}

resource "aws_security_group" "main" {
  for_each = local.vms

  name        = "${each.value.instance_name}-sg"
  description = "Allow RDP"
  vpc_id      = local.vpc_ids[each.value.vpc_name]

  ingress {
    from_port   = 3389
    to_port     = 3389
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Adjust or restrict for production
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${each.value.instance_name}-sg"
  }
}

resource "aws_instance" "main" {
  for_each = local.vms

  ami                    = each.value.ami_id
  instance_type          = each.value.instance_type
  subnet_id              = lookup(local.subnet_ids, each.value.subnet_name, "")
  vpc_security_group_ids = [aws_security_group.main[each.key].id]
  key_name               = local.key_name_to_use

  tags = {
    Name = each.value.instance_name
  }

  user_data = <<-EOF
    <powershell>
    $adminUser = "${each.value.admin_username}"
    $adminPass = ConvertTo-SecureString "${each.value.admin_password}" -AsPlainText -Force
    $userExists = Get-LocalUser -Name $adminUser -ErrorAction SilentlyContinue
    if ($userExists) {
      $userExists | Set-LocalUser -Password $adminPass
    } else {
      New-LocalUser -Name $adminUser -Password $adminPass -FullName "Admin User" -Description "Created by Terraform"
      Add-LocalGroupMember -Group "Administrators" -Member $adminUser
    }
    </powershell>
  EOF

  depends_on = [aws_key_pair.generate]
}

output "instance_public_ips" {
  description = "Public IPs of all Windows EC2 instances"
  value       = { for k, inst in aws_instance.main : k => inst.public_ip }
}

output "debug_keypair_exists" {
  value = local.keypair_exists
}

output "debug_key_name_to_use" {
  value = local.key_name_to_use
}
