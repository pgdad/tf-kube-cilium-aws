resource "aws_lb" "main" {
  name               = "${var.name_prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.subnet_ids

  enable_deletion_protection = var.enable_deletion_protection
  enable_http2               = true

  tags = merge(
    var.tags,
    {
      Name    = "${var.name_prefix}-alb"
      Purpose = "ingress-gateway"
      Type    = "application-load-balancer"
    }
  )
}

# Target group for ingress cluster v1
resource "aws_lb_target_group" "ingress_v1" {
  name_prefix = "ing-v1"
  port        = 30080
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 2
    timeout             = 5
    interval            = 30
    path                = var.health_check_path
    protocol            = "HTTP"
    matcher             = "200-399"
  }

  stickiness {
    type            = "lb_cookie"
    cookie_duration = 86400 # 24 hours
    enabled         = true
  }

  deregistration_delay = 30

  tags = merge(
    var.tags,
    {
      Name    = "${var.name_prefix}-ingress-v1-tg"
      Purpose = "ingress-target-group"
      Version = "v1"
    }
  )

  lifecycle {
    create_before_destroy = true
  }
}

# Target group for ingress cluster v2 (canary)
resource "aws_lb_target_group" "ingress_v2" {
  count = var.enable_canary ? 1 : 0

  name_prefix = "ing-v2"
  port        = 30080
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 2
    timeout             = 5
    interval            = 30
    path                = var.health_check_path
    protocol            = "HTTP"
    matcher             = "200-399"
  }

  stickiness {
    type            = "lb_cookie"
    cookie_duration = 86400
    enabled         = true
  }

  deregistration_delay = 30

  tags = merge(
    var.tags,
    {
      Name    = "${var.name_prefix}-ingress-v2-tg"
      Purpose = "ingress-target-group"
      Version = "v2"
    }
  )

  lifecycle {
    create_before_destroy = true
  }
}
