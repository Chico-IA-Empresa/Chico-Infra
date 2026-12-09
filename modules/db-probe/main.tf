# Host temporário de CONSULTA ao banco de Prod (db-probe).
# Diferente do rds-importer: não importa dump, não lê S3, não grava log próprio.
# Sem ingresso; SQL só para o SG do RDS; SSM para o operador; lease de até 4 h
# com Deny explícito antes/depois; credencial = UM segredo explícito.
variable "account_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Explicit target account required."
  }
}
variable "ami_id" { type = string }
variable "vpc_id" { type = string }
variable "subnet_id" { type = string }
variable "rds_security_group_id" { type = string }
variable "key_arn" {
  type = string
  validation {
    condition     = can(regex("^arn:aws:kms:sa-east-1:${var.account_id}:key/[a-zA-Z0-9-]+$", var.key_arn))
    error_message = "Only the target account's explicit Prod CMK is allowed."
  }
}
variable "secret_arns" {
  description = "One or two explicit secrets. Steady state: only the read-only probe role secret. Bootstrap window: that secret plus the RDS master, used once to create the role."
  type        = set(string)
  validation {
    condition = length(var.secret_arns) >= 1 && length(var.secret_arns) <= 2 && alltrue([
      for arn in var.secret_arns : startswith(arn, "arn:aws:secretsmanager:sa-east-1:${var.account_id}:secret:")
    ])
    error_message = "One or two explicit secrets of the target account are required."
  }
}
variable "not_before_utc" { type = string }
variable "expires_at_utc" {
  type = string
  validation {
    condition = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", var.expires_at_utc)) && try(
      timecmp(var.expires_at_utc, var.not_before_utc) > 0 && timecmp(var.expires_at_utc, timeadd(var.not_before_utc, "4h")) <= 0, false
    )
    error_message = "Explicit UTC lease of at most 4 hours required."
  }
}
locals {
  lease = {
    DateGreaterThanEquals = { "aws:CurrentTime" = var.not_before_utc }
    DateLessThan          = { "aws:CurrentTime" = var.expires_at_utc }
    StringEquals          = { "aws:RequestedRegion" = "sa-east-1" }
  }
  repository = "arn:aws:ecr:sa-east-1:${var.account_id}:repository/chico-workers"
  policy = {
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyBeforeLease"
        Effect    = "Deny"
        Action    = "*"
        Resource  = "*"
        Condition = { DateLessThan = { "aws:CurrentTime" = var.not_before_utc } }
      },
      {
        Sid       = "DenyAfterLease"
        Effect    = "Deny"
        Action    = "*"
        Resource  = "*"
        Condition = { DateGreaterThanEquals = { "aws:CurrentTime" = var.expires_at_utc } }
      },
      {
        Sid       = "SSMAgentChannels"
        Effect    = "Allow"
        Action    = ["ssm:UpdateInstanceInformation", "ssmmessages:CreateControlChannel", "ssmmessages:CreateDataChannel", "ssmmessages:OpenControlChannel", "ssmmessages:OpenDataChannel"]
        Resource  = "*"
        Condition = local.lease
      },
      {
        Sid       = "ResolveOnlyTheNamedSecrets"
        Effect    = "Allow"
        Action    = ["secretsmanager:GetSecretValue"]
        Resource  = sort(tolist(var.secret_arns))
        Condition = local.lease
      },
      {
        Sid       = "DecryptOnlyProdKeyThroughSecretsManager"
        Effect    = "Allow"
        Action    = ["kms:Decrypt", "kms:DescribeKey"]
        Resource  = var.key_arn
        Condition = merge(local.lease, { StringEquals = merge(local.lease.StringEquals, { "kms:ViaService" = ["secretsmanager.sa-east-1.amazonaws.com"] }) })
      },
      {
        Sid       = "EcrAuthorization"
        Effect    = "Allow"
        Action    = ["ecr:GetAuthorizationToken"]
        Resource  = "*"
        Condition = local.lease
      },
      {
        Sid       = "ReadOnlyWorkersRepository"
        Effect    = "Allow"
        Action    = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
        Resource  = local.repository
        Condition = local.lease
      },
    ]
  }
}
data "aws_ami" "selected" {
  owners = ["amazon"]
  filter {
    name   = "image-id"
    values = [var.ami_id]
  }
}
data "aws_subnet" "selected" { id = var.subnet_id }
resource "aws_iam_policy" "boundary" {
  name   = "chico-prod-db-probe-boundary"
  path   = "/chico/prod/"
  policy = jsonencode(local.policy)
}
resource "aws_iam_role" "this" {
  name                 = "chico-prod-db-probe"
  path                 = "/chico/prod/"
  permissions_boundary = aws_iam_policy.boundary.arn
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ec2.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}
resource "aws_iam_role_policy" "this" {
  name   = "db-probe-read-only"
  role   = aws_iam_role.this.id
  policy = jsonencode(local.policy)
}
resource "aws_iam_instance_profile" "this" {
  name = "chico-prod-db-probe"
  path = "/chico/prod/"
  role = aws_iam_role.this.name
}
resource "aws_security_group" "this" {
  name        = "chico-prod-db-probe"
  description = "Temporary read-only DB probe; no inbound network access"
  vpc_id      = var.vpc_id
  ingress     = []
  egress      = []
}
resource "aws_vpc_security_group_egress_rule" "https" {
  security_group_id = aws_security_group.this.id
  description       = "SSM, ECR and OS packages over TLS"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
resource "aws_vpc_security_group_egress_rule" "postgres" {
  security_group_id            = aws_security_group.this.id
  description                  = "SQL only to the Prod RDS security group"
  referenced_security_group_id = var.rds_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
resource "aws_vpc_security_group_ingress_rule" "postgres" {
  security_group_id            = var.rds_security_group_id
  description                  = "Temporary db-probe; remove with the module"
  referenced_security_group_id = aws_security_group.this.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
resource "aws_instance" "this" {
  ami                                  = var.ami_id
  instance_type                        = "t3.small"
  subnet_id                            = var.subnet_id
  vpc_security_group_ids               = [aws_security_group.this.id]
  associate_public_ip_address          = true
  instance_initiated_shutdown_behavior = "stop"
  iam_instance_profile                 = aws_iam_instance_profile.this.name
  monitoring                           = true
  ebs_optimized                        = true
  user_data_replace_on_change          = false
  user_data                            = join("\n", ["#!/bin/bash", "export CHICO_PROBE_EXPIRES_UTC='${var.expires_at_utc}'", file("${path.module}/bootstrap.sh")])
  credit_specification { cpu_credits = "standard" }
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    encrypted             = true
    kms_key_id            = var.key_arn
    delete_on_termination = true
  }
  tags = { Name = "chico-prod-db-probe", purpose = "db-probe-read-only", "expires-at-utc" = var.expires_at_utc }
  lifecycle {
    precondition {
      condition     = data.aws_ami.selected.architecture == "x86_64" && data.aws_ami.selected.state == "available" && startswith(data.aws_ami.selected.name, "al2023-ami-") && length(data.aws_ami.selected.product_codes) == 0 && data.aws_subnet.selected.vpc_id == var.vpc_id
      error_message = "Reviewed available x86 AL2023 AMI and subnet in the target VPC required."
    }
    precondition {
      condition     = timecmp(var.not_before_utc, plantimestamp()) <= 0 && timecmp(var.expires_at_utc, plantimestamp()) > 0
      error_message = "Plan must be inside the fixed reviewed lease; never extend a used host silently."
    }
  }
  depends_on = [aws_iam_role_policy.this]
}
output "instance_id" { value = aws_instance.this.id }
output "security_group_id" { value = aws_security_group.this.id }
