data "aws_ami" "ubuntu2" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

#Mount a separate EBS volume
# Persistent EBS volume - never destroyed
resource "aws_ebs_volume" "jenkins_data" {
  availability_zone = "ap-south-1a"
  size              = 30
  type              = "gp3"

  lifecycle {
    prevent_destroy = false  # never delete this using true and false opposite of this
  }

  tags = { Name = "jenkins-data" }
}

# Attach to bastion
resource "aws_volume_attachment" "jenkins_ebs" {
  device_name = "/dev/xvdf"
  volume_id   = aws_ebs_volume.jenkins_data.id
  instance_id = aws_instance.bastion.id
}
#Security Group
resource "aws_security_group" "bastion_sg" {
  name   = "bastion-sg"
  vpc_id = var.vpc_id

  # Only ALB can talk to Jenkins port
  ingress {
    description     = "Jenkins from ALB only"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [var.jenkins_alb_sg_id]
  }

  # No SSH ingress needed — SSM handles that
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project_name}-bastion-sg" }
}
resource "aws_instance" "bastion" {
  ami                         = data.aws_ami.ubuntu2.id
  instance_type               = var.instance_type
  subnet_id                   = var.private_subnet_az1_id
  user_data                   = file("${path.root}/userdata1.sh")

  vpc_security_group_ids = [aws_security_group.bastion_sg.id]
  iam_instance_profile   = aws_iam_instance_profile.bastion_profile.name

  tags = {
    Name = "Jenkins-Server"
  }
}


#IAM
resource "aws_iam_role" "bastion_role" {
  name = "${var.project_name}-bastion-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action    = "sts:AssumeRole"
        Effect    = "Allow"
        Principal = { Service = "ec2.amazonaws.com" }
      }
    ]
  })

  tags = { Name = "${var.project_name}-bastion-role" }
}

resource "aws_iam_role_policy_attachment" "bastion_ssm" {
  role       = aws_iam_role.bastion_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "bastion_scoped" {
  name = "${var.project_name}-bastion-scoped"
  role = aws_iam_role.bastion_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [

      # ── SSM: START sessions TO other instances (Ansible uses this) ────────
      {
        Sid    = "SSMStartSession"
        Effect = "Allow"
        Action = [
          "ssm:StartSession",
          "ssm:TerminateSession",
          "ssm:ResumeSession",
          "ssm:DescribeSessions",
          "ssm:DescribeInstanceInformation",
          "ssm:GetConnectionStatus"
        ]
        Resource = "arn:aws:ec2:ap-south-1:*:instance/*"
        Condition = {
          StringLike = {
            "ssm:resourceTag/aws:autoscaling:groupName" = "${var.project_name}*"
          }
        }
      },
      {
        Sid      = "SSMSessionDocument"
        Effect   = "Allow"
        Action   = ["ssm:StartSession"]
        Resource = "arn:aws:ssm:ap-south-1::document/AWS-StartSSHSession"
      },

      # ── S3: SSM Session Manager relay bucket (Ansible aws_ssm plugin) ─────
      # The aws_ssm connection plugin uploads/downloads files via S3 during
      # Ansible task execution (copy, fetch, template modules etc.).
      # HeadBucket  → checks the bucket exists before starting any session
      # PutObject   → Ansible controller uploads files/scripts to the bucket
      # GetObject   → target EC2 instance downloads them from the bucket
      # DeleteObject → cleanup after task completes
      # ListBucket  → needed for fetch module and directory sync tasks
      {
        Sid    = "SSMRelayBucketAccess"
        Effect = "Allow"
        Action = [
          "s3:HeadBucket",
          "s3:ListBucket",
          "s3:PutObject",
          "s3:GetObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "arn:aws:s3:::${var.project_name}-ssm-relay",        # bucket itself
          "arn:aws:s3:::${var.project_name}-ssm-relay/*"       # objects inside
        ]
      },
      # GetEncryptionConfiguration is required if the bucket has SSE enabled.
      # Scoped to bucket level only (not objects).
      {
        Sid    = "SSMRelayBucketEncryptionCheck"
        Effect = "Allow"
        Action = ["s3:GetEncryptionConfiguration"]
        Resource = "arn:aws:s3:::${var.project_name}-ssm-relay"
      },

      # ── ECR ───────────────────────────────────────────────────────────────
      {
        Sid      = "ECRAuthToken"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "ECRRepoAccess"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:PutImage",
          "ecr:DescribeRepositories",
          "ecr:ListImages"
        ]
        Resource = "arn:aws:ecr:ap-south-1:*:repository/${var.project_name}*"
      },

      # ── EC2: read-only describe (for Ansible dynamic inventory) ───────────
      {
        Sid    = "EC2Describe"
        Effect = "Allow"
        Action = [
          "ec2:DescribeInstances",
          "ec2:DescribeInstanceStatus",
          "ec2:DescribeImages",
          "ec2:DescribeSecurityGroups",
          "ec2:DescribeSubnets",
          "ec2:DescribeVpcs",
          "ec2:DescribeTags",
          "ec2:DescribeVolumes"
        ]
        Resource = "*"
      },

      # ── Secrets Manager ───────────────────────────────────────────────────
      {
        Sid    = "SecretsReadOnly"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret",
          "secretsmanager:ListSecretVersionIds"
        ]
        Resource = "arn:aws:secretsmanager:ap-south-1:*:secret:${var.project_name}/*"
      }
    ]
  })
}

resource "aws_iam_instance_profile" "bastion_profile" {
  name = "${var.project_name}-bastion-profile"
  role = aws_iam_role.bastion_role.name
}

#S3 bucket for ssm manager
resource "aws_s3_bucket" "ssm_relay" {
  bucket        = "${var.project_name}-ssm-relay"
  force_destroy = true

  tags = { Name = "${var.project_name}-ssm-relay" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "ssm_relay" {
  bucket = aws_s3_bucket.ssm_relay.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}


resource "aws_s3_bucket_public_access_block" "ssm_relay" {
  bucket                  = aws_s3_bucket.ssm_relay.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "ssm_relay" {
  bucket = aws_s3_bucket.ssm_relay.id

  rule {
    id     = "cleanup-ssm-sessions"
    status = "Enabled"

    expiration {
      days = 1   # SSM relay files are temporary — auto-delete after 1 day
    }
  }
}