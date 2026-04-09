# ─────────────────────────────────────────────────────────────────────────────
# Lambda Log-Cleanup Module
# Packages the Python handler, creates an IAM role, deploys the Lambda,
# and schedules it with EventBridge (CloudWatch Events).
# ─────────────────────────────────────────────────────────────────────────────

locals {
  function_name = "${var.project_name}-log-cleanup"
  zip_path      = "${path.module}/lambda_function.zip"
}

# ── Zip the Lambda source ─────────────────────────────────────────────────────
data "archive_file" "lambda_zip" {    
  type        = "zip"
  source_file = "${path.module}/lambda_function.py"
  output_path = local.zip_path
}

# ── IAM Role ──────────────────────────────────────────────────────────────────
resource "aws_iam_role" "log_cleanup" {
  name = "${local.function_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = {
    Name    = "${local.function_name}-role"
    Project = var.project_name
  }
}

# ── IAM Policy ───────────────────────────────────────────────────────────────
resource "aws_iam_role_policy" "log_cleanup" {
  name = "${local.function_name}-policy"
  role = aws_iam_role.log_cleanup.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # Allow Lambda to write its own logs
      {
        Sid    = "WriteSelfLogs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      },
      # Allow cleanup operations on all log groups
      {
        Sid    = "ManageLogGroups"
        Effect = "Allow"
        Action = [
          "logs:DescribeLogGroups",
          "logs:DescribeLogStreams",
          "logs:DeleteLogStream",
          "logs:DeleteLogGroup",
          "logs:PutRetentionPolicy"
        ]
        Resource = "*"
      }
    ]
  })
}

# ── Lambda Function ───────────────────────────────────────────────────────────
resource "aws_lambda_function" "log_cleanup" {
  function_name = local.function_name
  description   = "Deletes expired CloudWatch log streams and enforces retention policies"

  filename         = local.zip_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256

  role    = aws_iam_role.log_cleanup.arn
  runtime = "python3.12"
  handler = "lambda_function.lambda_handler"

  timeout     = 300   # 5 minutes — plenty for large accounts
  memory_size = 256

  environment {
    variables = {
      RETENTION_DAYS      = tostring(var.retention_days)
      DRY_RUN             = tostring(var.dry_run)
      LOG_GROUP_PREFIX    = var.log_group_prefix
      DELETE_EMPTY_GROUPS = tostring(var.delete_empty_groups)
    }
  }

  tags = {
    Name    = local.function_name
    Project = var.project_name
  }
}

# ── CloudWatch log group for the Lambda itself (with retention) ───────────────
resource "aws_cloudwatch_log_group" "log_cleanup" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = var.retention_days

  tags = {
    Name    = local.function_name
    Project = var.project_name
  }
}

# ── EventBridge Scheduler (runs every Sunday at 01:00 UTC) ───────────────────
resource "aws_cloudwatch_event_rule" "weekly" {
  name                = "${local.function_name}-weekly"
  description         = "Trigger log cleanup every Sunday at 01:00 UTC"
  schedule_expression = var.schedule_expression

  tags = {
    Name    = local.function_name
    Project = var.project_name
  }
}

resource "aws_cloudwatch_event_target" "weekly" {
  rule      = aws_cloudwatch_event_rule.weekly.name
  target_id = "LogCleanupLambda"
  arn       = aws_lambda_function.log_cleanup.arn
}

resource "aws_lambda_permission" "allow_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.log_cleanup.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.weekly.arn
}

# ── SNS alert if the Lambda itself errors ─────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "log_cleanup_errors" {
  alarm_name          = "${local.function_name}-errors"
  alarm_description   = "Log-cleanup Lambda threw errors during last run"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 86400   # 24 h
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.log_cleanup.function_name
  }

  alarm_actions = var.alarm_sns_arns
  ok_actions    = var.alarm_sns_arns
}
