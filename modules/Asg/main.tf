resource "aws_launch_template" "chuks_lt" {
  name_prefix            = join("-", [var.environment, var.name])
  image_id               = var.ami_id
  instance_type          = var.instance_type
  key_name               = var.key_name
  vpc_security_group_ids = [var.security_group_id]
  user_data              = var.user_data == "" ? null : base64encode(var.user_data)

  dynamic "iam_instance_profile" {
    for_each = var.instance_profile_name == null ? [] : [var.instance_profile_name]
    content {
      name = iam_instance_profile.value
    }
  }

  metadata_options {
    http_tokens = "required"
  }

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = join("-", [var.environment, var.name])
    }
  }
}

resource "aws_autoscaling_group" "chuks_asg" {
  name                      = join("-", [var.environment, var.name])
  min_size                  = var.min_size
  max_size                  = var.max_size
  desired_capacity          = var.desired_capacity
  vpc_zone_identifier       = var.subnet_ids
  target_group_arns         = var.target_group_arns
  health_check_type         = length(var.target_group_arns) > 0 ? "ELB" : "EC2"
  health_check_grace_period = 300

  launch_template {
    id      = aws_launch_template.chuks_lt.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = join("-", [var.environment, var.name])
    propagate_at_launch = true
  }


  lifecycle {
    ignore_changes = [desired_capacity]
  }
}

resource "aws_autoscaling_policy" "cpu" {
  name                   = "${var.environment}-${var.name}-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.chuks_asg.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.cpu_target
  }
}