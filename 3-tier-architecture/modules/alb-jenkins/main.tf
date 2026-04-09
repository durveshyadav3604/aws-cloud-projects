# Internal ALB for Jenkins
resource "aws_lb" "jenkins_alb" {
  name               = "${var.project_name}-jenkins-alb"
  internal           = false                   # ✅ internal, not public
  load_balancer_type = "application"
  security_groups    = [var.jenkins_alb_sg_id]
  subnets            = [var.public_subnet_az1_id, var.public_subnet_az2_id]
  enable_deletion_protection = false

  tags = {
    Name = "${var.project_name}-jenkins-alb"
  }
}

# Target group pointing to Jenkins port 8080
resource "aws_lb_target_group" "jenkins_tg" {
  name        = "${var.project_name}-jenkins-tg"
  target_type = "instance"
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = var.vpc_id

  health_check {
    enabled             = true
    interval            = 30
    path                = "/login"           # Jenkins login page
    port                = "traffic-port"
    timeout             = 6
    matcher             = 200
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Attach bastion EC2 to target group
resource "aws_lb_target_group_attachment" "jenkins_attachment" {
  target_group_arn = aws_lb_target_group.jenkins_tg.arn
  target_id        = var.bastion_instance_id     # bastion runs Jenkins
  port             = 8080
}

# Listener on port 80 → forward to Jenkins
resource "aws_lb_listener" "jenkins_listener" {
  load_balancer_arn = aws_lb.jenkins_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.jenkins_tg.arn
  }
}

