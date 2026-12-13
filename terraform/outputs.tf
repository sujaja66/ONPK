output "public_ip" {
  description = "Public IP of the EC2 instance"
  value       = aws_instance.minikube.public_ip
}

output "app_url" {
  description = "Open this in your browser (5-10 minutes after apply, when the setup has finished)"
  value       = "http://${aws_instance.minikube.public_ip}:${var.app_node_port}"
}

output "ssh_command" {
  description = "Log in to the instance"
  value       = "ssh ubuntu@${aws_instance.minikube.public_ip}"
}

output "setup_log_command" {
  description = "Watch the automatic installation (run after ssh)"
  value       = "sudo tail -f /var/log/cloud-init-output.log"
}

output "allowed_cidr" {
  description = "The only address allowed to reach SSH and the app"
  value       = local.allowed_cidr
}
