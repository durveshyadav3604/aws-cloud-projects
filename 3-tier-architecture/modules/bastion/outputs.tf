output "bastion_instance_id" {
  value       = aws_instance.bastion.id
  description = "Bastion EC2 instance ID"
}
output "bastion_sg_id" {
  value = aws_security_group.bastion_sg.id
}