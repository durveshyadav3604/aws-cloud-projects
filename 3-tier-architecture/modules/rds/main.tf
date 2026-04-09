# generate random password
resource "random_password" "db_password" {
  length  = 16
  special = true
  override_special = "!#$%&*"
}

# create secret
resource "aws_secretsmanager_secret" "db_secret" {
  name = "rds-mysql-credentials67"
}

# store username & password
resource "aws_secretsmanager_secret_version" "db_secret_version" {
  secret_id = aws_secretsmanager_secret.db_secret.id

  secret_string = jsonencode({
    username = "durvesh"
    password = random_password.db_password.result
  })
}

# read secret
data "aws_secretsmanager_secret_version" "db_creds" {
  secret_id  = aws_secretsmanager_secret.db_secret.id
  depends_on = [aws_secretsmanager_secret_version.db_secret_version]
}

# create security group for the database
resource "aws_security_group" "database_security_group" {
  name        = "database security group"
  description = "enable mysql/aurora access on port 3306"
  vpc_id      = var.vpc_id

  ingress {
    description      = "mysql/aurora access"
    from_port        = 3306
    to_port          = 3306
    protocol         = "tcp"
    security_groups  = [var.ec2_security_group_id]
  }
  tags   = {
    Name = "database security group"
  }
}


# create the subnet group for the rds instance
resource "aws_db_subnet_group" "database_subnet_group" {
  name         = "db-secure-subnets"
  subnet_ids   = [var.secure_subnet_az1_id, var.secure_subnet_az2_id]
  description  = "rds in secure subnet"

  tags   = {
    Name = "db-secure-subnets"
  }
}


# create the rds instance
resource "aws_db_instance" "db_instance" {
  engine                  = "mysql"
  engine_version          = "8.4.7"
  multi_az                = true
  identifier              = "durveshy"
  username                = jsondecode(data.aws_secretsmanager_secret_version.db_creds.secret_string)["username"]
  password                = jsondecode(data.aws_secretsmanager_secret_version.db_creds.secret_string)["password"]
   # ── right-sizing: driven by variables, not hardcoded ──
  instance_class       = var.db_instance_class
  allocated_storage    = var.db_allocated_storage
  max_allocated_storage = var.db_max_allocated_storage  # storage autoscaling

  # ── right-sizing: gp3 is cheaper + faster than gp2 ──
  storage_type = "gp3"
  
  # ── right-sizing: Performance Insights (free tier = 7 days) ──
  performance_insights_enabled          = true
  performance_insights_retention_period = 7
  backup_retention_period = 1

  publicly_accessible     = false
  deletion_protection     = false
  db_subnet_group_name    = aws_db_subnet_group.database_subnet_group.name
  vpc_security_group_ids  = [aws_security_group.database_security_group.id]
  db_name                 = "app"
  skip_final_snapshot     = true

  #Enable logs export to CloudWatch
  enabled_cloudwatch_logs_exports = ["error", "general", "slowquery"]
  parameter_group_name = aws_db_parameter_group.rds_params.name
}
# Logs
resource "aws_cloudwatch_log_group" "rds_logs" {
  name              = "/aws/rds/instance/${aws_db_instance.db_instance.id}/error"
  retention_in_days = 7
}

resource "aws_cloudwatch_log_group" "rds_general_logs" {
  name              = "/aws/rds/instance/${aws_db_instance.db_instance.id}/general"
  retention_in_days = 7
}

resource "aws_cloudwatch_log_group" "rds_slowquery_logs" {
  name              = "/aws/rds/instance/${aws_db_instance.db_instance.id}/slowquery"
  retention_in_days = 7
}

resource "aws_db_parameter_group" "rds_params" {
  name   = "my-rds-params"
  family = "mysql8.4"  # adjust to your version

  parameter {
    name  = "general_log"
    value = "1"
  }

  parameter {
    name  = "slow_query_log"
    value = "1"
  }

  parameter {
    name  = "long_query_time"
    value = "2"   # log queries slower than 2 seconds
  }

  parameter {
    name  = "log_output"
    value = "FILE"  # must be FILE, not TABLE
  }
}
#RDS Read Replica
resource "aws_db_instance" "read_replica" {
  identifier              = "durvesh-replica"
  replicate_source_db     = aws_db_instance.db_instance.identifier
  instance_class          = var.db_instance_class
  storage_type            = "gp3"
  publicly_accessible     = false
  skip_final_snapshot     = true

  depends_on = [aws_db_instance.db_instance]
}
resource "aws_computeoptimizer_enrollment_status" "opt_in" {
  status = "Active"
}
