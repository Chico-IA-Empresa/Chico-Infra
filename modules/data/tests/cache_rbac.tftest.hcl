mock_provider "aws" {}
variables {
  env               = "uat"
  account_id        = "123456789012"
  subnet_ids        = ["subnet-test1", "subnet-test2"]
  cache_sg_id       = "sg-cache"
  availability_zone = "sa-east-1a"
  valkey_version    = "8.2"
  data_key_arn      = "arn:aws:kms:sa-east-1:123456789012:key/test-only"
  rds_enabled       = false
  cache_app_users = {
    "chico-api" = {
      access_string  = "on ~* &* +@all -@admin"
      url_secret_arn = "arn:aws:secretsmanager:sa-east-1:123456789012:secret:chico/uat/api/REDIS_URL-test"
    }
  }
}

run "managed_group_replaces_default_and_feeds_the_secret" {
  command = plan
  assert {
    condition     = aws_elasticache_user.default[0].user_name == "default" && aws_elasticache_user.default[0].access_string == "off -@all" && aws_elasticache_user.default[0].engine == "valkey"
    error_message = "O default do grupo gerenciado fica desligado e sem permissão nenhuma."
  }
  assert {
    condition     = aws_elasticache_user.app["chico-api"].user_id == "chico-uat-chico-api" && aws_elasticache_user.app["chico-api"].passwords_wo_version == 1
    error_message = "Usuário da API com senha write-only versionada."
  }
  assert {
    condition     = aws_elasticache_user_group.this[0].user_group_id == "chico-uat" && length(aws_elasticache_user_group.this[0].user_ids) == 2
    error_message = "Grupo chico-uat com default desligado + usuário da API."
  }
  assert {
    condition     = contains(aws_elasticache_replication_group.this[0].user_group_ids, "chico-uat")
    error_message = "O cluster usa o grupo gerenciado."
  }
  assert {
    condition     = aws_secretsmanager_secret_version.cache_url["chico-api"].secret_id == var.cache_app_users["chico-api"].url_secret_arn && aws_secretsmanager_secret_version.cache_url["chico-api"].secret_string_wo_version == 1
    error_message = "A REDIS_URL vai para o segredo indicado, write-only e na mesma versão da senha."
  }
  assert {
    condition     = aws_elasticache_replication_group.this[0].transit_encryption_mode == "required"
    error_message = "TLS continua obrigatório (rediss://)."
  }
}

run "external_group_still_works_alone" {
  command = plan
  variables {
    cache_app_users      = {}
    cache_user_group_ids = ["reviewed-test-group"]
  }
  assert {
    condition     = length(aws_elasticache_user.app) == 0 && length(aws_elasticache_user_group.this) == 0 && length(aws_secretsmanager_secret_version.cache_url) == 0
    error_message = "Sem cache_app_users nada de RBAC é criado aqui."
  }
  assert {
    condition     = aws_elasticache_replication_group.this[0].user_group_ids == toset(["reviewed-test-group"])
    error_message = "Grupo revisado de fora segue sendo usado sozinho."
  }
}

run "cache_without_any_group_is_refused" {
  command = plan
  variables {
    cache_app_users      = {}
    cache_user_group_ids = []
  }
  expect_failures = [var.cache_user_group_ids]
}

run "nopass_user_is_refused" {
  command = plan
  variables {
    cache_app_users = {
      "chico-api" = {
        access_string  = "on nopass ~* +@all"
        url_secret_arn = "arn:aws:secretsmanager:sa-east-1:123456789012:secret:chico/uat/api/REDIS_URL-test"
      }
    }
  }
  expect_failures = [var.cache_app_users]
}

run "no_cache_no_rbac" {
  command = plan
  variables {
    cache_enabled      = false
    rds_enabled        = true
    rds_sg_id          = "sg-rds"
    postgres_version   = "16.1"
    uat_empty_database = true
  }
  assert {
    condition     = length(aws_elasticache_user.app) == 0 && length(aws_elasticache_user.default) == 0 && length(aws_secretsmanager_secret_version.cache_url) == 0
    error_message = "Cache desligado não cria usuário, grupo nem segredo."
  }
}
