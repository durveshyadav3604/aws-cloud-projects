region                   = "ap-south-1"
project_name             = "awsinfra"
vpc_cidr                 = "172.16.0.0/16"
public_subnet_az1_cidr   = "172.16.0.0/20"
public_subnet_az2_cidr   = "172.16.16.0/20"
private_subnet_az1_cidr  = "172.16.128.0/20"
private_subnet_az2_cidr  = "172.16.144.0/20"
secure_subnet_az1_cidr   = "172.16.160.0/20"
secure_subnet_az2_cidr   = "172.16.176.0/20"
user_data                = "userdata.sh"
key_name                 = "linux-key2"
email                    = "durvesh.yadav3604@gmail.com"
instance_type            = "t2.medium"
db_instance_class        = "db.m5.large"
db_allocated_storage     = "100"
db_max_allocated_storage = "250"
budget_name              = "monthly-cost-budget"
budget_limit             = "50"








