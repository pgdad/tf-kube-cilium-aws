# HTTP listener with weighted routing
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type = "forward"

    forward {
      target_group {
        arn    = aws_lb_target_group.ingress_v1.arn
        weight = var.v1_weight
      }

      dynamic "target_group" {
        for_each = var.enable_canary ? [1] : []
        content {
          arn    = aws_lb_target_group.ingress_v2[0].arn
          weight = var.v2_weight
        }
      }

      stickiness {
        enabled  = true
        duration = 86400
      }
    }
  }
}

# HTTPS listener (if certificate provided)
resource "aws_lb_listener" "https" {
  count = var.certificate_arn != "" ? 1 : 0

  load_balancer_arn = aws_lb.main.arn
  port              = "443"
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn

  default_action {
    type = "forward"

    forward {
      target_group {
        arn    = aws_lb_target_group.ingress_v1.arn
        weight = var.v1_weight
      }

      dynamic "target_group" {
        for_each = var.enable_canary ? [1] : []
        content {
          arn    = aws_lb_target_group.ingress_v2[0].arn
          weight = var.v2_weight
        }
      }

      stickiness {
        enabled  = true
        duration = 86400
      }
    }
  }
}
