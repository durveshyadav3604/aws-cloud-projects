resource "aws_sns_topic" "budget_alerts" {
  name = "budget-alerts-topic"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.budget_alerts.arn
  protocol  = "email"
  endpoint  = var.email
}

resource "aws_budgets_budget" "monthly_budget" {
  name              = var.budget_name
  budget_type       = "COST"
  limit_amount      = var.budget_limit
  limit_unit        = "USD"
  time_unit         = "MONTHLY"
  account_id        = data.aws_caller_identity.current.account_id
  time_period_start = "2026-04-01_00:00"

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 50
    threshold_type            = "PERCENTAGE"
    notification_type         = "FORECASTED"
    subscriber_sns_topic_arns = [aws_sns_topic.budget_alerts.arn]
  }

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 80
    threshold_type            = "PERCENTAGE"
    notification_type         = "ACTUAL"
    subscriber_sns_topic_arns = [aws_sns_topic.budget_alerts.arn]
  }

  tags = {
    Name = "AWS_budget"
  }
}

resource "aws_sns_topic_policy" "budget_policy" {
  arn = aws_sns_topic.budget_alerts.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowAccountOwner"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "sns:Publish"
        Resource = aws_sns_topic.budget_alerts.arn
      },
      {
        Sid    = "AllowBudgetsToPublish"
        Effect = "Allow"
        Principal = {
          Service = "budgets.amazonaws.com"
        }
        Action   = "sns:Publish"
        Resource = aws_sns_topic.budget_alerts.arn
      },
      {
        Sid    = "AllowCostAnomalyDetection"
        Effect = "Allow"
        Principal = {
          Service = "costalerts.amazonaws.com"
        }
        Action   = "sns:Publish"
        Resource = aws_sns_topic.budget_alerts.arn
      }
    ]
  })
}
# ──────────────────────────────────────────────
# Cost Anomaly Detection - All AWS Services
# ──────────────────────────────────────────────
resource "aws_ce_anomaly_monitor" "all_services" {
  name         = "all-services-anomaly-monitor"
  monitor_type = "DIMENSIONAL"

  monitor_dimension = "SERVICE"
}
resource "aws_ce_anomaly_subscription" "alert" {
  name      = "anomaly-alert-subscription"
  frequency = "IMMEDIATE"

  monitor_arn_list = [
    aws_ce_anomaly_monitor.all_services.arn
  ]

  subscriber {
    type    = "SNS"
    address = aws_sns_topic.budget_alerts.arn
  }

  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      values        = ["20"]
      match_options = ["GREATER_THAN_OR_EQUAL"]
    }
  }
}

#S3 bucket
resource "aws_s3_bucket" "cost_reports" {
  bucket = "durvesh-march-aws-cost-usage-reports-bucket"
  force_destroy = true

  tags = {
    Name = "CostUsageReports"
  }
}
resource "aws_s3_bucket_versioning" "cost_reports_versioning" {
  bucket = aws_s3_bucket.cost_reports.id

  versioning_configuration {
    status = "Enabled"
  }
}
data "aws_caller_identity" "current" {}

#Enable S3 Public Access Block
resource "aws_s3_bucket_public_access_block" "cost_reports" {
  bucket = aws_s3_bucket.cost_reports.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
#Enable S3 Encryption
resource "aws_s3_bucket_server_side_encryption_configuration" "cost_reports" {
  bucket = aws_s3_bucket.cost_reports.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

#Allow Billing Service to Write to S3
resource "aws_s3_bucket_policy" "billing_policy" {
  bucket = aws_s3_bucket.cost_reports.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid = "AWSBillingWrite"
        Effect = "Allow"

        Principal = {
          Service = "billingreports.amazonaws.com"
        }

        Action = [
          "s3:GetBucketAcl",
          "s3:GetBucketPolicy"
        ]

        Resource = aws_s3_bucket.cost_reports.arn
      },
      {
        Sid = "AWSBillingWriteObjects"
        Effect = "Allow"

        Principal = {
          Service = "billingreports.amazonaws.com"
        }
        Condition = {
        StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }

        Action = [
          "s3:PutObject"
        ]

        Resource = "${aws_s3_bucket.cost_reports.arn}/*"
      }
    ]
  })
}

terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      configuration_aliases = [aws.billing]
    }
  }
}
resource "aws_cur_report_definition" "cost_usage_report" {

  provider = aws.billing
  report_name = "aws-cost-report"

  time_unit = "DAILY"

  format      = "Parquet"
  compression = "Parquet"

  additional_schema_elements = [
    "RESOURCES"
  ]

  additional_artifacts = ["ATHENA"]

  s3_bucket = aws_s3_bucket.cost_reports.bucket
  s3_region = "us-east-1"

  s3_prefix = "cost-reports"

  report_versioning      = "OVERWRITE_REPORT"
  refresh_closed_reports = true
  depends_on = [
    aws_s3_bucket_policy.billing_policy
  ]
}

#Athena Database for Cost Queries
resource "aws_athena_database" "cost_db" {
  name   = "aws_cost_analysis"
  bucket = aws_s3_bucket.cost_reports.bucket
}