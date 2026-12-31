resource "aws_lb" "load_balancer" {
  name = substr("${var.environment}-${var.name}-lb", 0, 31)
  tags = {
    Name = "${var.environment}-${var.name}-alb"
  }
  internal           = var.internal
  load_balancer_type = var.alb_type
  subnets            = var.subnets
  security_groups    = [var.security_group]
}


resource "aws_lb_target_group" "target_group" {
  name     = substr("${var.environment}-${var.name}-tg", 0, 31)
  protocol = "HTTP"
  port     = 80
  vpc_id   = var.vpc_id

  health_check {
    protocol            = "HTTP"
    port                = 80
    healthy_threshold   = 3
    unhealthy_threshold = 3
    interval            = 30
    path                = var.health_check_path
    matcher             = var.health_check_matcher
  }
}

resource "aws_lb_listener" "listener" {
  load_balancer_arn = aws_lb.load_balancer.arn
  port              = 80
  protocol          = "HTTP"


  dynamic "default_action" {
    for_each = var.enable_https ? [] : [1]

    content {
      target_group_arn = aws_lb_target_group.target_group.arn
      type             = "forward"
    }
  }

  dynamic "default_action" {
    for_each = var.enable_https ? [1] : []

    content {
      type = "redirect"

      redirect {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
  }
}

# When HTTPS redirect is enabled, the health-check path must return 200 on
# port 80 or the ALB will mark every target unhealthy (a 301 never matches
# the default "200" matcher).  This rule intercepts the health-check path
# before the catch-all redirect and returns a fixed 200 response.
resource "aws_lb_listener_rule" "healthz" {
  count        = var.enable_https ? 1 : 0
  listener_arn = aws_lb_listener.listener.arn
  priority     = 1

  condition {
    path_pattern {
      values = [var.health_check_path]
    }
  }

  action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "ok"
      status_code  = "200"
    }
  }
}

resource "aws_lb_listener" "https" {
  count             = var.enable_https ? 1 : 0
  load_balancer_arn = aws_lb.load_balancer.arn
  port              = 443
  protocol          = "HTTPS"
  certificate_arn   = var.certificate_arn
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"

  default_action {
    target_group_arn = aws_lb_target_group.target_group.arn
    type             = "forward"
  }
}

resource "aws_route53_record" "tooling" {
  count   = var.manage_dns ? 1 : 0
  zone_id = var.zone_id
  name    = var.tooling_hostname
  type    = "A"
  alias {
    name                   = aws_lb.load_balancer.dns_name
    zone_id                = aws_lb.load_balancer.zone_id
    evaluate_target_health = true
  }
}
resource "aws_route53_record" "wordpress" {
  count   = var.manage_dns ? 1 : 0
  zone_id = var.zone_id
  name    = var.wordpress_hostname
  type    = "A"
  alias {
    name                   = aws_lb.load_balancer.dns_name
    zone_id                = aws_lb.load_balancer.zone_id
    evaluate_target_health = true
  }
}



