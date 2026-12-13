# CMK própria do cache. A chave do RDS (alias/aws/rds) é gerenciada pela AWS e só
# aceita uso via RDS (confirmado: CreateReplicationGroup falhou com "KMS key access
# is denied"); a chave de dados de recuperação tem política restrita a logs.
# A política delega a IAM da conta (padrão), que é o que o ElastiCache precisa.
resource "aws_kms_key" "cache" {
  count                   = var.provision_enabled ? 1 : 0
  description             = "chico prod - criptografia em repouso do Valkey"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "EnableAccountIAMDelegation"
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${var.account_id}:root" }
      Action    = "kms:*"
      Resource  = "*"
    }]
  })
  depends_on = [module.funding]
}
resource "aws_kms_alias" "cache" {
  count         = var.provision_enabled ? 1 : 0
  name          = "alias/chico/prod/cache"
  target_key_id = aws_kms_key.cache[0].key_id
}

module "cache" {
  count  = var.provision_enabled ? 1 : 0
  source = "../../modules/data"

  env                       = "prod"
  account_id                = var.account_id
  rds_enabled               = false
  cache_enabled             = true
  subnet_ids                = var.subnet_ids
  cache_sg_id               = var.cache_sg_id
  availability_zone         = var.availability_zone
  valkey_version            = var.valkey_version
  data_key_arn              = aws_kms_key.cache[0].arn
  cache_app_users           = { for n, u in var.cache_app_users : n => { access_string = u.access_string, url_secret_arn = u.url_secret } }
  cache_credentials_version = var.cache_credentials_version
  alarm_topic_arns          = var.alarm_topic_arns

  depends_on = [module.funding]
}

output "cache_address" { value = try(module.cache[0].cache_address, null) }
