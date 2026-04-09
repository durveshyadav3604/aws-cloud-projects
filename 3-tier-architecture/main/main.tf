terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

provider "aws" {
  region = var.region
}
provider "aws" {
  alias  = "billing"
  region = "us-east-1"
}


# create vpc
module "vpc" {
  source                  = "../modules/vpc"
  region                  = var.region
  project_name            = var.project_name
  vpc_cidr                = var.vpc_cidr
  public_subnet_az1_cidr  = var.public_subnet_az1_cidr
  public_subnet_az2_cidr  = var.public_subnet_az2_cidr
  private_subnet_az1_cidr = var.private_subnet_az1_cidr
  private_subnet_az2_cidr = var.private_subnet_az2_cidr
  secure_subnet_az1_cidr  = var.secure_subnet_az1_cidr
  secure_subnet_az2_cidr  = var.secure_subnet_az2_cidr
}

# create nat gateway
module "natgateway" {
  source                = "../modules/natgateway"
  public_subnet_az1_id  = module.vpc.public_subnet_az1_id
  internet_gateway      = module.vpc.internet_gateway
  public_subnet_az2_id  = module.vpc.public_subnet_az2_id
  vpc_id                = module.vpc.vpc_id
  private_subnet_az1_id = module.vpc.private_subnet_az1_id
  private_subnet_az2_id = module.vpc.private_subnet_az2_id
}

# create security group
module "security_group" {
  source        = "../modules/security_group"
  vpc_id        = module.vpc.vpc_id
  bastion_sg_id = module.bastion.bastion_sg_id
  vpc_cidr      = var.vpc_cidr
}

# create alb
module "application_load_balancer" {
  source               = "../modules/alb"
  project_name         = module.vpc.project_name
  alb_sg_id            = module.security_group.alb_sg_id
  public_subnet_az1_id = module.vpc.public_subnet_az1_id
  public_subnet_az2_id = module.vpc.public_subnet_az2_id
  vpc_id               = module.vpc.vpc_id
}

# create ec2
module "ec2" {
  source                = "../modules/ec2"
  vpc_id                = module.vpc.vpc_id
  region                = var.region
  ec2_security_group_id = module.security_group.ec2_security_group_id
}
#create rds
module "rds" {
  source                   = "../modules/rds"
  vpc_id                   = module.vpc.vpc_id
  ec2_security_group_id    = module.security_group.ec2_security_group_id
  secure_subnet_az1_id     = module.vpc.secure_subnet_az1_id
  secure_subnet_az2_id     = module.vpc.secure_subnet_az2_id
  db_instance_class        = var.db_instance_class
  db_allocated_storage     = var.db_allocated_storage
  db_max_allocated_storage = var.db_max_allocated_storage
}

# create ASG
module "asg" {
  source                    = "../modules/asg"
  project_name              = module.vpc.project_name
  private_subnet_az1_id     = module.vpc.private_subnet_az1_id
  private_subnet_az2_id     = module.vpc.private_subnet_az2_id
  application_load_balancer = module.application_load_balancer.application_load_balancer
  alb_target_group_arn      = module.application_load_balancer.alb_target_group_arn
  ec2_security_group_id     = module.security_group.ec2_security_group_id
  instance_type             = var.instance_type
  key_name                  = var.key_name
  iam_ec2_instance_profile  = module.ec2.iam_ec2_instance_profile
  user_data                 = file("${path.module}/userdata.sh")

}

#monitoring
module "monitoring" {
  source               = "../modules/monitoring"
  project_name         = module.vpc.project_name
  region               = var.region
  email                = var.email
  alb_arn              = module.application_load_balancer.alb_arn_suffix              # ← use dedicated arn_suffix output
  alb_target_group_arn = module.application_load_balancer.alb_target_group_arn_suffix # ← already returns arn_suffix
  asg_name             = module.asg.asg_name
  scale_out_policy_arn = module.asg.scale_out_policy_arn
  scale_in_policy_arn  = module.asg.scale_in_policy_arn
  db_instance_id       = module.rds.db_instance_id
  read_replica_id      = module.rds.read_replica_id
}
#bastion ec2
module "bastion" {
  source                = "../modules/bastion"
  project_name          = "myproject"
  instance_type         = var.instance_type
  private_subnet_az1_id = module.vpc.private_subnet_az1_id
  internet_gateway      = module.vpc.internet_gateway
  vpc_id                = module.vpc.vpc_id
  jenkins_alb_sg_id     = module.security_group.jenkins_alb_sg_id
}
#budget modules
module "aws-budget" {
  source = "../modules/aws-budget"

  budget_name  = var.budget_name
  budget_limit = var.budget_limit
  email        = var.email
  providers = {
    aws         = aws
    aws.billing = aws.billing
  }
}

#Lambda Log cleanup
module "lambda_log_cleanup" {
  source = "../modules/lambda-log-cleanup"

  project_name        = var.project_name
  retention_days      = 30
  dry_run             = false
  log_group_prefix    = "" # clean ALL log groups; set e.g. "/aws/lambda" to narrow scope
  delete_empty_groups = true
  schedule_expression = "cron(0 1 ? * SUN *)" # Every Sunday 01:00 UTC
  alarm_sns_arns      = [module.monitoring.sns_topic_arn]
}

#Jenkins ALB
module "jenkins_alb" {
  source               = "../modules/alb-jenkins"
  project_name         = module.vpc.project_name
  jenkins_alb_sg_id    = module.security_group.jenkins_alb_sg_id
  public_subnet_az1_id = module.vpc.public_subnet_az1_id
  public_subnet_az2_id = module.vpc.public_subnet_az2_id
  vpc_id               = module.vpc.vpc_id
  bastion_instance_id  = module.bastion.bastion_instance_id # ✅ already in your outputs
}

# WAF — attached to main ALB
module "waf" {
  source       = "../modules/waf"
  project_name = module.vpc.project_name
  alb_arn      = module.application_load_balancer.alb_arn # full ARN, not arn_suffix
}








