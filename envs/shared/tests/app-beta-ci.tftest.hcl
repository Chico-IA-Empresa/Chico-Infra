mock_provider "aws" {
  override_during = plan
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:sa-east-1:123456789012:key/11111111-1111-1111-1111-111111111111" }
  }
}
mock_provider "aws" {
  alias           = "billing"
  override_during = plan
}
variables {
  account_id                   = "123456789012"
  release_ci_import_existing   = false
  owner                        = "synthetic-only"
  cost_center                  = "synthetic-only"
  audit_bucket_name            = "synthetic-audit-only"
  audit_access_log_bucket_name = "synthetic-audit-access-only"
  access_log_retention_days    = 30
  audit_kms_key_arn            = "arn:aws:kms:sa-east-1:123456789012:key/synthetic-test"
  oidc_provider_arn            = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
  state_bucket_arn             = "arn:aws:s3:::synthetic-state-only"
  alert_emails                 = ["synthetic-only@example.invalid"]
  budget_limits                = { account = 200, shared = 10, dev = 10, uat = 60, prod = 120 }
  oidc_bindings = {
    ci-publish-beta-bonus-uat = { scope = "uat", repository = "Chico-IA-Empresa/Bonus-Score", environment = "beta-uat", writable_state = false, state_access = false }
    ci-publish-beta-cash-uat  = { scope = "uat", repository = "Chico-IA-Empresa/Score-cash", environment = "beta-uat", writable_state = false, state_access = false }
  }
  verified_oidc_subjects = {
    ci-publish-beta-bonus-uat = "repo:Chico-IA-Empresa@261416008/Bonus-Score@1439048192:environment:beta-uat"
    ci-publish-beta-cash-uat  = "repo:Chico-IA-Empresa@261416008/Score-cash@1416890829:environment:beta-uat"
  }
  credit_approval = { account_id = "123456789012", evidence_reference = "synthetic-mock-only", reviewed_on = "2026-01-01", expires_on = "2099-01-01", all_charges_covered = true, shutdown_reserve_confirmed = true }
}

run "app_beta_disabled_by_default" {
  command = plan
  variables { provision_enabled = true }
  assert {
    condition     = length(aws_iam_policy.app_beta_ci) == 0 && length(aws_iam_role_policy_attachment.app_beta_ci) == 0 && output.app_beta_ci_review == null
    error_message = "Inputs Shared existentes não ganham as policies dos betas por padrão."
  }
}

run "app_beta_cannot_bypass_provision_gate" {
  command = plan
  variables { app_beta_ci = { review_reference = "synthetic-only", distribution_ids = { bonus = "E1AAAAAAAAAAAA", cash = "E2BBBBBBBBBBBB" } } }
  assert {
    condition     = length(aws_iam_policy.app_beta_ci) == 0
    error_message = "Opt-in não contorna provision_enabled."
  }
}

run "app_beta_exact_grants" {
  command = plan
  variables {
    provision_enabled = true
    app_beta_ci       = { review_reference = "synthetic-only", distribution_ids = { bonus = "E1AAAAAAAAAAAA", cash = "E2BBBBBBBBBBBB" } }
  }
  assert {
    condition     = length(aws_iam_policy.app_beta_ci) == 2 && aws_iam_role_policy_attachment.app_beta_ci["bonus"].role == "ci-publish-beta-bonus-uat" && aws_iam_role_policy_attachment.app_beta_ci["cash"].role == "ci-publish-beta-cash-uat"
    error_message = "Uma policy por app, presa à role do próprio repositório."
  }
  assert {
    condition = jsondecode(aws_iam_policy.app_beta_ci["bonus"].policy) == jsondecode(jsonencode({ Version = "2012-10-17", Statement = [
      { Effect = "Allow", Action = ["s3:ListBucket"], Resource = "arn:aws:s3:::chico-uat-site-bonus-123456789012" },
      { Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"], Resource = "arn:aws:s3:::chico-uat-site-bonus-123456789012/*" },
      { Effect = "Allow", Action = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"], Resource = "arn:aws:cloudfront::123456789012:distribution/E1AAAAAAAAAAAA" }
    ] }))
    error_message = "Só o bucket e a distribuição do próprio site; o outro app, state, SSM, ECS e ECR ficam fora."
  }
  assert {
    condition     = output.app_beta_ci_review.sites["cash"].subject == "repo:Chico-IA-Empresa@261416008/Score-cash@1416890829:environment:beta-uat" && !output.app_beta_ci_review.state_access
    error_message = "Subject exato do Environment beta-uat do Score-cash."
  }
}

run "app_beta_rejects_foreign_repository" {
  command = plan
  variables {
    provision_enabled = true
    app_beta_ci       = { review_reference = "synthetic-only", distribution_ids = { bonus = "E1AAAAAAAAAAAA", cash = "E2BBBBBBBBBBBB" } }
    oidc_bindings = {
      ci-publish-beta-bonus-uat = { scope = "uat", repository = "Chico-IA-Empresa/Chico-Back", environment = "beta-uat", writable_state = false, state_access = false }
      ci-publish-beta-cash-uat  = { scope = "uat", repository = "Chico-IA-Empresa/Score-cash", environment = "beta-uat", writable_state = false, state_access = false }
    }
  }
  expect_failures = [aws_iam_policy.app_beta_ci["bonus"]]
}

run "app_beta_rejects_wrong_environment" {
  command = plan
  variables {
    provision_enabled = true
    app_beta_ci       = { review_reference = "synthetic-only", distribution_ids = { bonus = "E1AAAAAAAAAAAA", cash = "E2BBBBBBBBBBBB" } }
    oidc_bindings = {
      ci-publish-beta-bonus-uat = { scope = "uat", repository = "Chico-IA-Empresa/Bonus-Score", environment = "infra-apply-uat", writable_state = false, state_access = false }
      ci-publish-beta-cash-uat  = { scope = "uat", repository = "Chico-IA-Empresa/Score-cash", environment = "beta-uat", writable_state = false, state_access = false }
    }
  }
  expect_failures = [aws_iam_policy.app_beta_ci["bonus"]]
}

run "app_beta_rejects_missing_distribution" {
  command = plan
  variables {
    provision_enabled = true
    app_beta_ci       = { review_reference = "synthetic-only", distribution_ids = { bonus = "E1AAAAAAAAAAAA" } }
  }
  expect_failures = [var.app_beta_ci]
}

run "app_beta_rejects_missing_immutable_subject" {
  command = plan
  variables {
    provision_enabled      = true
    app_beta_ci            = { review_reference = "synthetic-only", distribution_ids = { bonus = "E1AAAAAAAAAAAA", cash = "E2BBBBBBBBBBBB" } }
    verified_oidc_subjects = {}
  }
  expect_failures = [aws_iam_policy.app_beta_ci["bonus"], aws_iam_policy.app_beta_ci["cash"]]
}

run "app_beta_rejects_foreign_custom_subject" {
  command = plan
  variables {
    provision_enabled = true
    app_beta_ci       = { review_reference = "synthetic-only", distribution_ids = { bonus = "E1AAAAAAAAAAAA", cash = "E2BBBBBBBBBBBB" } }
    verified_oidc_subjects = {
      ci-publish-beta-bonus-uat = "repo:Chico-IA-Empresa@261416008/Bonus-Score@1439048192:ref:refs/heads/main"
      ci-publish-beta-cash-uat  = "repo:Chico-IA-Empresa@261416008/Score-cash@1416890829:environment:beta-uat"
    }
  }
  expect_failures = [aws_iam_policy.app_beta_ci["bonus"]]
}
