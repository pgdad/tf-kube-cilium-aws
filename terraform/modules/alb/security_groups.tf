resource "aws_security_group" "alb" {
  name_prefix = "${var.name_prefix}-alb-sg"
  description = "Security group for ALB"
  vpc_id      = var.vpc_id

  # Ingress from specified IPs only
  dynamic "ingress" {
    for_each = var.allowed_cidr_blocks
    content {
      from_port   = 80
      to_port     = 80
      protocol    = "tcp"
      cidr_blocks = [ingress.value]
    }
  }

  dynamic "ingress" {
    for_each = var.allowed_cidr_blocks
    content {
      from_port   = 443
      to_port     = 443
      protocol    = "tcp"
      cidr_blocks = [ingress.value]
    }
  }

  # Egress to node security groups on NodePort
  egress {
    from_port       = 30080
    to_port         = 30080
    protocol        = "tcp"
    security_groups = var.node_security_group_ids
  }

  tags = merge(
    var.tags,
    {
      Name    = "${var.name_prefix}-alb-sg"
      Purpose = "alb"
    }
  )

  lifecycle {
    create_before_destroy = true
  }
}

# Allow ALB to reach nodes
resource "aws_security_group_rule" "alb_to_nodes" {
  for_each = toset(var.node_security_group_ids)

  type                     = "ingress"
  from_port                = 30080
  to_port                  = 30080
  protocol                 = "tcp"
  security_group_id        = each.value
  source_security_group_id = aws_security_group.alb.id
}
