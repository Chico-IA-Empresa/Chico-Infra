mock_provider "aws" {
  mock_data "aws_ami" {
    defaults = { architecture = "x86_64", state = "available", name = "al2023-ami-synthetic", product_codes = [] }
  }
  mock_data "aws_subnet" {
    defaults = { vpc_id = "vpc-test" }
  }
}
variables {
  account_id            = "123456789012"
  ami_id                = "ami-test"
  vpc_id                = "vpc-test"
  subnet_id             = "subnet-test"
  rds_security_group_id = "sg-rds-test"
  key_arn               = "arn:aws:kms:sa-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
  secret_arns           = ["arn:aws:secretsmanager:sa-east-1:123456789012:secret:synthetic-abcdef"]
  not_before_utc        = timeadd(timestamp(), "-1h")
  expires_at_utc        = timeadd(timestamp(), "1h")
}
run "restricted_probe" {
  command = plan
  assert {
    condition     = jsondecode(aws_iam_policy.boundary.policy) == jsondecode(aws_iam_role_policy.this.policy)
    error_message = "Boundary must cap every allowed permission."
  }
  assert {
    condition     = local.policy.Statement[0].Effect == "Deny" && local.policy.Statement[1].Effect == "Deny" && length(local.policy.Statement[3].Resource) == 1
    error_message = "Keep explicit lease denials and the exact secret scope."
  }
  assert {
    condition     = length(aws_security_group.this.ingress) == 0 && aws_vpc_security_group_egress_rule.postgres.referenced_security_group_id == var.rds_security_group_id && aws_vpc_security_group_egress_rule.postgres.to_port == 5432
    error_message = "No inbound ports; SQL egress only to the RDS SG."
  }
  assert {
    condition     = aws_instance.this.metadata_options[0].http_tokens == "required" && aws_instance.this.root_block_device[0].encrypted
    error_message = "Use IMDSv2 and an encrypted disk."
  }
  assert {
    condition     = !contains([for s in local.policy.Statement : s.Sid], "ReadOneDumpVersion") && alltrue([for s in local.policy.Statement : !contains(try(tolist(s.Action), [s.Action]), "s3:GetObject")])
    error_message = "The probe never reads S3 or dumps."
  }
}
run "reject_lease_over_four_hours" {
  command = plan
  variables {
    expires_at_utc = timeadd(timestamp(), "6h")
  }
  expect_failures = [var.expires_at_utc]
}
run "reject_secret_of_other_account" {
  command = plan
  variables {
    secret_arns = ["arn:aws:secretsmanager:sa-east-1:999999999999:secret:other-abcdef"]
  }
  expect_failures = [var.secret_arns]
}
run "reject_more_than_two_secrets" {
  command = plan
  variables {
    secret_arns = [
      "arn:aws:secretsmanager:sa-east-1:123456789012:secret:a-abcdef",
      "arn:aws:secretsmanager:sa-east-1:123456789012:secret:b-abcdef",
      "arn:aws:secretsmanager:sa-east-1:123456789012:secret:c-abcdef",
    ]
  }
  expect_failures = [var.secret_arns]
}
