variable "region" {
  description = "AWS region required by the assignment"
  type        = string
  default     = "eu-central-1"
}

variable "project_name" {
  description = "Prefix for resource names and tags"
  type        = string
  default     = "tasklist"
}

variable "repo_url" {
  description = "HTTPS URL of your PUBLIC GitHub repository with the charts folder"
  type        = string

  validation {
    condition     = can(regex("^https://github\\.com/.+/.+", var.repo_url))
    error_message = "repo_url must look like https://github.com/<user>/<repo>.git"
  }
}

variable "repo_branch" {
  description = "Branch that the instance clones and deploys"
  type        = string
  default     = "main"
}

variable "instance_type" {
  description = "EC2 type. minikube needs at least 2 vCPU and 4 GB RAM. m7i-flex.large (2 vCPU, 8 GB) is free-tier eligible; t3.medium is not."
  type        = string
  default     = "m7i-flex.large"
}

variable "root_volume_size" {
  description = "Disk size in GB. The default 8 GB is too small for minikube and the images."
  type        = number
  default     = 30
}

variable "ssh_public_key_path" {
  description = "Your public SSH key, uploaded to AWS so you can log in to the instance"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "allowed_cidr" {
  description = "Who may reach SSH and the app. null = your current public IP (/32), found automatically."
  type        = string
  default     = null
}

variable "app_node_port" {
  description = "NodePort of the frontend Service. Must match charts/frontend/values-ec2.yaml."
  type        = number
  default     = 30080
}

variable "vpc_cidr" {
  description = "IP range of the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "IP range of the public subnet"
  type        = string
  default     = "10.0.1.0/24"
}

variable "helm_version" {
  description = "Helm version installed on the instance"
  type        = string
  default     = "4.3.3"
}
