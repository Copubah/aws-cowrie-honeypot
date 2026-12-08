module "networking" {
  source       = "./modules/networking"
  project_name = var.project_name
}

module "security" {
  source        = "./modules/security"
  project_name  = var.project_name
  vpc_id        = module.networking.vpc_id
  log_group_arn = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/cowrie/${var.project_name}"
}

# Keep existing state addresses attached to the resources after the refactor.
moved {
  from = aws_vpc.honeypot
  to   = module.networking.aws_vpc.honeypot
}

moved {
  from = aws_subnet.public
  to   = module.networking.aws_subnet.public
}

moved {
  from = aws_internet_gateway.igw
  to   = module.networking.aws_internet_gateway.igw
}

moved {
  from = aws_route_table.public
  to   = module.networking.aws_route_table.public
}

moved {
  from = aws_route_table_association.public
  to   = module.networking.aws_route_table_association.public
}

moved {
  from = aws_security_group.honeypot
  to   = module.security.aws_security_group.honeypot
}

moved {
  from = module.network
  to   = module.networking
}

moved {
  from = module.security_group
  to   = module.security
}

# Ubuntu 24.04 AMI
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

data "aws_caller_identity" "current" {}

module "compute" {
  source                = "./modules/compute"
  project_name          = var.project_name
  instance_type         = var.instance_type
  ami_id                = data.aws_ami.ubuntu.id
  subnet_id             = module.networking.public_subnet_id
  security_group_id     = module.security.security_group_id
  instance_profile      = module.security.instance_profile_name
  user_data_path        = "${path.root}/scripts/user_data.sh"
  cowrie_log_group_name = module.monitoring.log_group_name
}

module "monitoring" {
  source       = "./modules/monitoring"
  project_name = var.project_name
  instance_id  = module.compute.instance_id
  alert_email  = var.alert_email
}
