# SNS Topic for Alerts
resource "aws_sns_topic" "alerts" {
  name = "${var.project_name}-alerts1"
}

resource "aws_sns_topic_subscription" "email_sub" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.email
}
# Create IAM role for cloudwatch to SNS email
resource "aws_sns_topic_policy" "sns_policy" {
  arn    = aws_sns_topic.alerts.arn
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "cloudwatch.amazonaws.com"
        }
        Action   = "SNS:Publish"
        Resource = aws_sns_topic.alerts.arn
      }
    ]
  })
}


# CloudWatch Alarms for ASG EC2 (high-cpu)
resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  alarm_name          = "${var.project_name}-EC2-HighCPU"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  datapoints_to_alarm = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = 75

  dimensions = {
    AutoScalingGroupName = var.asg_name
  }

  alarm_actions = [
    aws_sns_topic.alerts.arn,
    var.scale_out_policy_arn
  ]
}
# CloudWatch Alarms for (low-cpu)
resource "aws_cloudwatch_metric_alarm" "low_cpu" {
  alarm_name          = "${var.project_name}-EC2-LowCPU"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 2
  datapoints_to_alarm = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = 25

  dimensions = {
    AutoScalingGroupName = var.asg_name
  }

  alarm_actions = [
    aws_sns_topic.alerts.arn,
    var.scale_in_policy_arn
  ]
  depends_on = [
    aws_sns_topic_subscription.email_sub
  ]
}
# Memory Alarm
resource "aws_cloudwatch_metric_alarm" "high_memory" {
  alarm_name          = "${var.project_name}-HighMemory"
  namespace           = "CWAgent"
  metric_name         = "mem_used_percent"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 3
  datapoints_to_alarm = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"

  dimensions = {
    AutoScalingGroupName = var.asg_name
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
}
# Disk Alarm
resource "aws_cloudwatch_metric_alarm" "high_disk" {
  alarm_name          = "${var.project_name}-HighDisk"
  namespace           = "CWAgent"
  metric_name         = "disk_used_percent"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 3
  datapoints_to_alarm = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"

  dimensions = {
    AutoScalingGroupName = var.asg_name
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
}

# CloudWatch Alarms for ALB
resource "aws_cloudwatch_metric_alarm" "alb_5xx" {
  alarm_name          = "${var.project_name}-ALB-5XXErrors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "HTTPCode_Target_5XX_Count"
  namespace           = "AWS/ApplicationELB"
  period              = 300
  statistic           = "Sum"
  threshold           = 5
  alarm_description   = "Alarm when ALB returns 5xx errors"
  dimensions = {
    TargetGroup  = var.alb_target_group_arn
    LoadBalancer = var.alb_arn
  }
  alarm_actions = [aws_sns_topic.alerts.arn]
}
# ALB Unhealthy Host Alarm
resource "aws_cloudwatch_metric_alarm" "alb_unhealthy" {
  alarm_name          = "${var.project_name}-ALB-UnhealthyHosts"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  evaluation_periods  = 2
  metric_name         = "UnHealthyHostCount"
  namespace           = "AWS/ApplicationELB"
  statistic           = "Average"
  period              = 300

  dimensions = {
    TargetGroup  = var.alb_target_group_arn
    LoadBalancer = var.alb_arn
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
}
resource "aws_cloudwatch_metric_alarm" "billing_alarm" {
  alarm_name          = "aws-billing-alert"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "EstimatedCharges"
  namespace           = "AWS/Billing"
  period              = 21600
  statistic           = "Maximum"
  threshold           = 10
  alarm_description   = "Alert when AWS charges exceed $10"
  treat_missing_data  = "notBreaching"

  dimensions = {
    Currency = "USD"
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
}
#RDS
# ── CPU Utilization ──────────────────────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "rds_cpu" {
  alarm_name          = "${var.project_name}-RDS-HighCPU"
  alarm_description   = "CPU > 80% for 10 min — consider upgrading instance class"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = 80

  dimensions = {
    DBInstanceIdentifier = var.db_instance_id
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]  # notify on recovery too
}

# ── Free Storage Space ───────────────────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "rds_storage" {
  alarm_name          = "${var.project_name}-RDS-LowStorage"
  alarm_description   = "Free storage < 2 GB — storage autoscaling should trigger; investigate if it doesn't"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 2
  metric_name         = "FreeStorageSpace"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = 2000000000  # 2 GB in bytes

  dimensions = {
    DBInstanceIdentifier = var.db_instance_id
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}

# ── Replica Lag ──────────────────────────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "rds_replica_lag" {
  alarm_name          = "${var.project_name}-RDS-ReplicaLag"
  alarm_description   = "Replica lag > 30 s — replica may be falling behind under write load"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "ReplicaLag"
  namespace           = "AWS/RDS"
  period              = 60
  statistic           = "Average"
  threshold           = 30  # seconds

  dimensions = {
    DBInstanceIdentifier = var.read_replica_id
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}

# ── Freeable Memory low ──────────────────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "rds_memory_low" {
  alarm_name          = "${var.project_name}-RDS-LowMemory"
  alarm_description   = "Freeable memory < 128 MB — consider a memory-optimised instance class (r8g)"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 3
  metric_name         = "FreeableMemory"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = 134217728  # 128 MB in bytes

  dimensions = {
    DBInstanceIdentifier = var.db_instance_id
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}


# DASHBOARD
resource "aws_cloudwatch_dashboard" "billing_dashboard" {
  dashboard_name = "aws-billing-dashboard"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6

        properties = {
          title  = "AWS Estimated Charges"
          view   = "timeSeries"
          region = "us-east-1"
          stat   = "Maximum"
          period = 21600

          metrics = [
            ["AWS/Billing", "EstimatedCharges", "Currency", "USD"]
          ]
        }
      }
    ]
  })
}

# CloudWatch Dashboard
resource "aws_cloudwatch_dashboard" "dashboard" {
  dashboard_name = "${var.project_name}-dashboard"

  dashboard_body = jsonencode({
    widgets = [

      # ── Row 1: EC2 / ASG ──────────────────────────────────────────────────

      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 8
        height = 6
        properties = {
          title   = "EC2 CPU Utilization"
          view    = "timeSeries"
          stacked = false
          stat    = "Average"
          period  = 300
          region  = var.region
          metrics = [
            ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.asg_name]
          ]
          annotations = {
            horizontal = [
              { label = "High CPU (75%)", value = 75, color = "#ff0000" },
              { label = "Low CPU (25%)",  value = 25, color = "#ff9900" }
            ]
          }
          yAxis = { left = { min = 0, max = 100 } }
        }
      },

      {
        type   = "metric"
        x      = 8
        y      = 0
        width  = 8
        height = 6
        properties = {
          title   = "EC2 Memory Used (%)"
          view    = "timeSeries"
          stacked = false
          stat    = "Average"
          period  = 300
          region  = var.region
          metrics = [
            ["CWAgent", "mem_used_percent", "AutoScalingGroupName", var.asg_name]
          ]
          annotations = {
            horizontal = [
              { label = "High Memory (80%)", value = 80, color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0, max = 100 } }
        }
      },

      {
        type   = "metric"
        x      = 16
        y      = 0
        width  = 8
        height = 6
        properties = {
          title   = "EC2 Disk Used (%)"
          view    = "timeSeries"
          stacked = false
          stat    = "Average"
          period  = 300
          region  = var.region
         metrics = [
          ["CWAgent", "disk_used_percent", "AutoScalingGroupName", var.asg_name]
         ]
          annotations = {
            horizontal = [
              { label = "High Disk (80%)", value = 80, color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0, max = 100 } }
        }
      },

      # ── Row 2: ALB ────────────────────────────────────────────────────────

      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6
        properties = {
          title   = "ALB 5XX Error Count"
          view    = "timeSeries"
          stacked = false
          stat    = "Sum"
          period  = 300
          region  = var.region
          metrics = [
            [
              "AWS/ApplicationELB",
              "HTTPCode_Target_5XX_Count",
              "TargetGroup",  var.alb_target_group_arn,
              "LoadBalancer", var.alb_arn
            ]
          ]
          annotations = {
            horizontal = [
              { label = "Error threshold (5)", value = 5, color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0 } }
        }
      },

      {
        type   = "metric"
        x      = 12
        y      = 6
        width  = 12
        height = 6
        properties = {
          title   = "ALB Unhealthy Host Count"
          view    = "timeSeries"
          stacked = false
          stat    = "Average"
          period  = 300
          region  = var.region
          metrics = [
            [
              "AWS/ApplicationELB",
              "UnHealthyHostCount",
              "TargetGroup",  var.alb_target_group_arn,
              "LoadBalancer", var.alb_arn
            ]
          ]
          annotations = {
            horizontal = [
              { label = "Any unhealthy host (>0)", value = 0, color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0 } }
        }
      },

      # ── Row 3: Alarm status overview ──────────────────────────────────────

      {
        type   = "alarm"
        x      = 0
        y      = 12
        width  = 24
        height = 4
        properties = {
          title  = "Alarm Status Overview"
          region = var.region
          alarms = [
            aws_cloudwatch_metric_alarm.high_cpu.arn,
            aws_cloudwatch_metric_alarm.low_cpu.arn,
            aws_cloudwatch_metric_alarm.high_memory.arn,
            aws_cloudwatch_metric_alarm.high_disk.arn,
            aws_cloudwatch_metric_alarm.alb_5xx.arn,
            aws_cloudwatch_metric_alarm.alb_unhealthy.arn,
          ]
        }
      },

      # ── Row 4: Request / healthy host counts ──────────────────────────────

      {
        type   = "metric"
        x      = 0
        y      = 16
        width  = 12
        height = 6
        properties = {
          title   = "ALB Request Count"
          view    = "timeSeries"
          stacked = false
          stat    = "Sum"
          period  = 300
          region  = var.region
          metrics = [
            [
              "AWS/ApplicationELB",
              "RequestCount",
              "LoadBalancer", var.alb_arn
            ]
          ]
          annotations = {
            horizontal = []
          }
          yAxis = { left = { min = 0 } }
        }
      },

      {
        type   = "metric"
        x      = 12
        y      = 16
        width  = 12
        height = 6
        properties = {
          title   = "ALB Healthy Host Count"
          view    = "timeSeries"
          stacked = false
          stat    = "Average"
          period  = 300
          region  = var.region
          metrics = [
            [
              "AWS/ApplicationELB",
              "HealthyHostCount",
              "TargetGroup",  var.alb_target_group_arn,
              "LoadBalancer", var.alb_arn
            ]
          ]
          annotations = {
            horizontal = []
          }
          yAxis = { left = { min = 0 } }
        }
      }

    ]
  })
}
# RDS dashboard
resource "aws_cloudwatch_dashboard" "rds_dashboard" {
  dashboard_name = "${var.project_name}-RDS-Dashboard"

  dashboard_body = jsonencode({
    widgets = [
      # ── Title ──────────────────────────────────────────────────────────────
      {
        type   = "text"
        x      = 0
        y      = 0
        width  = 24
        height = 1
        properties = {
          markdown = "# RDS Monitoring Dashboard — ${var.project_name}"
        }
      },

      # ── CPU Utilization ────────────────────────────────────────────────────
      {
        type   = "metric"
        x      = 0
        y      = 1
        width  = 8
        height = 6
        properties = {
          title  = "CPU Utilization"
          view   = "timeSeries"
          region = var.region
          metrics = [
            ["AWS/RDS", "CPUUtilization", "DBInstanceIdentifier", var.db_instance_id,
              { stat = "Average", period = 300, label = "CPU %" }]
          ]
          annotations = {
            horizontal = [
              { value = 80, label = "Alarm threshold (80%)", color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0, max = 100, label = "Percent" } }
          alarms = [aws_cloudwatch_metric_alarm.rds_cpu.arn]
        }
      },

      # ── Free Storage Space ─────────────────────────────────────────────────
      {
        type   = "metric"
        x      = 8
        y      = 1
        width  = 8
        height = 6
        properties = {
          title  = "Free Storage Space"
          view   = "timeSeries"
          region = var.region
          metrics = [
            ["AWS/RDS", "FreeStorageSpace", "DBInstanceIdentifier", var.db_instance_id,
              { stat = "Average", period = 300, label = "Free Storage (bytes)" }]
          ]
          annotations = {
            horizontal = [
              { value = 2000000000, label = "Alarm threshold (~2 GB)", color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0, label = "Bytes" } }
          alarms = [aws_cloudwatch_metric_alarm.rds_storage.arn]
        }
      },

      # ── Replica Lag ────────────────────────────────────────────────────────
      {
        type   = "metric"
        x      = 16
        y      = 1
        width  = 8
        height = 6
        properties = {
          title  = "Replica Lag"
          view   = "timeSeries"
          region = var.region
          metrics = [
            ["AWS/RDS", "ReplicaLag", "DBInstanceIdentifier", var.read_replica_id,
              { stat = "Average", period = 60, label = "Lag (seconds)" }]
          ]
          annotations = {
            horizontal = [
              { value = 30, label = "Alarm threshold (30s)", color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0, label = "Seconds" } }
          alarms = [aws_cloudwatch_metric_alarm.rds_replica_lag.arn]
        }
      },

      # ── Alarm Status Panel ─────────────────────────────────────────────────
      {
        type   = "alarm"
        x      = 0
        y      = 7
        width  = 24
        height = 3
        properties = {
          title = "Alarm Status"
          alarms = [
            aws_cloudwatch_metric_alarm.rds_cpu.arn,
            aws_cloudwatch_metric_alarm.rds_storage.arn,
            aws_cloudwatch_metric_alarm.rds_replica_lag.arn,
            aws_cloudwatch_metric_alarm.rds_memory_low.arn,
          ]
        }
      },

      # ── Database Connections ───────────────────────────────────────────────
      {
        type   = "metric"
        x      = 0
        y      = 10
        width  = 8
        height = 6
        properties = {
          title  = "Database Connections"
          view   = "timeSeries"
          region = var.region
          metrics = [
            ["AWS/RDS", "DatabaseConnections", "DBInstanceIdentifier", var.db_instance_id,
              { stat = "Average", period = 300, label = "Connections" }]
          ]
          yAxis = { left = { min = 0, label = "Count" } }
        }
      },

      # ── Read / Write IOPS ──────────────────────────────────────────────────
      {
        type   = "metric"
        x      = 8
        y      = 10
        width  = 8
        height = 6
        properties = {
          title  = "Read / Write IOPS"
          view   = "timeSeries"
          region = var.region
          metrics = [
            ["AWS/RDS", "ReadIOPS", "DBInstanceIdentifier", var.db_instance_id,
              { stat = "Average", period = 300, label = "Read IOPS" }],
            ["AWS/RDS", "WriteIOPS", "DBInstanceIdentifier", var.db_instance_id,
              { stat = "Average", period = 300, label = "Write IOPS" }]
          ]
          yAxis = { left = { min = 0, label = "IOPS" } }
        }
      },

      # ── Freeable Memory ────────────────────────────────────────────────────
      {
        type   = "metric"
        x      = 16
        y      = 10
        width  = 8
        height = 6
        properties = {
          title  = "Freeable Memory"
          view   = "timeSeries"
          region = var.region
          metrics = [
            ["AWS/RDS", "FreeableMemory", "DBInstanceIdentifier", var.db_instance_id,
              { stat = "Average", period = 300, label = "Freeable Memory (bytes)" }]
          ]
          annotations = {
            horizontal = [
              { value = 134217728, label = "Alarm threshold (128 MB)", color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0, label = "Bytes" } }
          alarms = [aws_cloudwatch_metric_alarm.rds_memory_low.arn]
        }
      },
    ]
  })
}