mock_provider "aws" {
  alias = "us_east_1"
}
mock_provider "aws" {
  mock_data "aws_ami" { defaults = { architecture = "arm64", state = "available", name = "al2023-ami-ecs-hvm-2023.0.20251101-kernel-6.1-arm64" } }
}
variables {
  account_id        = "123456789012"
  owner             = "local-fixture"
  cost_center       = "local-fixture"
  az_names          = ["sa-east-1a", "sa-east-1b"]
  provision_enabled = true
  credit_approval   = { account_id = "123456789012", evidence_reference = "test-only", reviewed_on = "2026-01-01", expires_on = "2099-01-01", all_charges_covered = true, shutdown_reserve_confirmed = true }
}
run "empty_database_gets_its_own_key" {
  command = plan
  variables {
    rds_enabled      = true
    cache_enabled    = false
    empty_database   = true
    database_name    = "chico"
    postgres_version = "16.6"
  }
  assert {
    condition     = length(aws_kms_key.data) == 1 && aws_kms_alias.data[0].name == "alias/chico/uat/data" && aws_kms_key.data[0].enable_key_rotation
    error_message = "RDS de UAT sem chave explícita ganha alias/chico/uat/data, com rotação."
  }
  assert {
    condition     = strcontains(aws_kms_key.data[0].policy, "/aws/rds/instance/chico-uat/postgresql") && length(module.data) == 1
    error_message = "A chave só cifra o log do Postgres de UAT para o CloudWatch Logs; o banco sobe vazio."
  }
}
run "no_data_key_without_rds" {
  command = plan
  assert {
    condition     = length(aws_kms_key.data) == 0 && length(module.data) == 0
    error_message = "Sem banco, nenhuma chave de dados."
  }
}
run "explicit_key_wins" {
  command = plan
  variables {
    rds_enabled      = true
    cache_enabled    = false
    empty_database   = true
    postgres_version = "16.6"
    data_key_arn     = "arn:aws:kms:sa-east-1:123456789012:key/explicit-test-only"
  }
  assert {
    condition     = length(aws_kms_key.data) == 0
    error_message = "data_key_arn explícito dispensa a chave do root."
  }
}
run "cache_rbac_feeds_the_api_redis_url_secret" {
  command = plan
  variables {
    foundation_enabled = true
    rds_enabled        = false
    cache_enabled      = true
    valkey_version     = "8.2"
    data_key_arn       = "arn:aws:kms:sa-east-1:123456789012:key/explicit-test-only"
    secret_names       = ["api/REDIS_URL"]
    cache_app_users = {
      "chico-api" = { access_string = "on ~* &* +@all -@admin", url_secret = "api/REDIS_URL" }
    }
  }
  override_resource {
    target          = module.app_stack.aws_kms_key.this
    override_during = plan
    values          = { arn = "arn:aws:kms:sa-east-1:123456789012:key/stack-key" }
  }
  override_resource {
    target          = module.configuration[0].aws_secretsmanager_secret.this["api/REDIS_URL"]
    override_during = plan
    values          = { arn = "arn:aws:secretsmanager:sa-east-1:123456789012:secret:chico/uat/api/REDIS_URL-AbCdEf" }
  }
  assert {
    condition     = module.data[0].cache_url_secret_ids["chico-api"] == "arn:aws:secretsmanager:sa-east-1:123456789012:secret:chico/uat/api/REDIS_URL-AbCdEf"
    error_message = "A REDIS_URL do usuário chico-api vai para o segredo api/REDIS_URL da configuração."
  }
  assert {
    condition     = length(module.data) == 1 && length(module.configuration) == 1
    error_message = "Cache ligado com RBAC gerenciado sobe o módulo data junto com o segredo api/REDIS_URL."
  }
}

run "app_sites_get_us_east_1_certificate_and_static_site" {
  command = plan
  variables {
    app_sites = { bonus = "bonus.example.invalid", cash = "cash.example.invalid" }
  }
  override_resource {
    target          = aws_acm_certificate_validation.app_site["bonus"]
    override_during = plan
    values          = { certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-00000000b0b0" }
  }
  override_resource {
    target          = aws_acm_certificate_validation.app_site["cash"]
    override_during = plan
    values          = { certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-00000000ca5e" }
  }
  assert {
    condition     = length(module.app_site) == 2 && aws_acm_certificate.app_site["bonus"].domain_name == "bonus.example.invalid"
    error_message = "Cada site ganha certificado próprio e um módulo static-site."
  }
}

run "no_app_sites_by_default" {
  command = plan
  assert {
    condition     = length(module.app_site) == 0 && length(aws_acm_certificate.app_site) == 0
    error_message = "Sem app_sites, nada de CloudFront nem certificado em us-east-1."
  }
}
