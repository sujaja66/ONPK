# Basic path of the assignment: one EC2 instance with minikube in a public subnet.
#
#   Internet --> Internet Gateway --> public subnet --> EC2 (minikube) --> NodePort 30080 --> frontend
#                                                       Security Group: only SSH + 30080, only from your IP

# ---------------------------------------------------------------- your IP
# Your current public IP, so the Security Group is not open to the whole internet (0.0.0.0/0).
data "http" "my_ip" {
  url = "https://checkip.amazonaws.com"
}

locals {
  allowed_cidr      = coalesce(var.allowed_cidr, "${chomp(data.http.my_ip.response_body)}/32")
  availability_zone = "${var.region}a"
}

# ---------------------------------------------------------------- network
# Official community module. It creates the VPC, the public subnet,
# the Internet Gateway and the route table with the 0.0.0.0/0 -> IGW route.
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = "${var.project_name}-vpc"
  cidr = var.vpc_cidr

  azs            = [local.availability_zone]
  public_subnets = [var.public_subnet_cidr]

  # Instances in the public subnet get a public IP automatically.
  map_public_ip_on_launch = true

  # No private subnets, so no NAT Gateway (it costs money every hour).
  enable_nat_gateway = false

  enable_dns_hostnames = true
  enable_dns_support   = true
}

# ---------------------------------------------------------------- firewall
resource "aws_security_group" "minikube" {
  name        = "${var.project_name}-minikube"
  description = "SSH and the TaskList NodePort, only from the allowed IP"
  vpc_id      = module.vpc.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "ssh" {
  security_group_id = aws_security_group.minikube.id
  description       = "SSH from my IP"
  cidr_ipv4         = local.allowed_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

resource "aws_vpc_security_group_ingress_rule" "app" {
  security_group_id = aws_security_group.minikube.id
  description       = "TaskList frontend NodePort from my IP"
  cidr_ipv4         = local.allowed_cidr
  ip_protocol       = "tcp"
  from_port         = var.app_node_port
  to_port           = var.app_node_port
}

# Outgoing traffic is needed to install packages and pull images.
resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.minikube.id
  description       = "All outgoing traffic"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# ---------------------------------------------------------------- instance
# Newest official Ubuntu 24.04 LTS image from Canonical.
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_key_pair" "this" {
  key_name   = "${var.project_name}-key"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

resource "aws_instance" "minikube" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = module.vpc.public_subnets[0]
  vpc_security_group_ids = [aws_security_group.minikube.id]
  key_name               = aws_key_pair.this.key_name

  # Runs once on the first boot: installs Docker, kubectl, minikube and Helm,
  # starts minikube and deploys the three charts. No manual step needed.
  user_data = templatefile("${path.module}/user_data.sh.tftpl", {
    repo_url     = var.repo_url
    repo_branch  = var.repo_branch
    node_port    = var.app_node_port
    helm_version = var.helm_version
  })
  # A change in the script creates a new instance (the script only runs on first boot).
  user_data_replace_on_change = true

  root_block_device {
    volume_size = var.root_volume_size
    volume_type = "gp3"
    encrypted   = true
  }

  # Instance metadata only with session tokens (IMDSv2).
  metadata_options {
    http_tokens = "required"
  }

  tags = {
    Name = "${var.project_name}-minikube"
  }
}
