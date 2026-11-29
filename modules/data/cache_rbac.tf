# Grupo RBAC do Valkey gerenciado aqui, com a senha FORA do state.
#
# Cada usuário de aplicação recebe uma senha aleatória gerada na execução
# (ver `cache_app_passwords`) e escrita, na MESMA execução, em dois atributos
# write-only: `passwords_wo` do usuário ElastiCache
# e `secret_string_wo` do segredo que a task lê como REDIS_URL. Assim a senha
# nunca existe fora da AWS, e a URL completa (rediss://usuario:senha@host:6379/0)
# chega à aplicação só pelo Secrets Manager.
#
# O usuário `default` é trocado por um desabilitado (`off -@all`): a doc da AWS
# manda substituí-lo, porque o default original aceita tudo sem senha.
#
# Rotação: incrementar `cache_credentials_version`. A versão também precisa
# subir se o replication group for recriado (endpoint novo) — os atributos
# write-only só são reescritos quando a versão muda. Depois da rotação, as
# tasks precisam reiniciar para ler o segredo novo (force-new-deployment ou
# troca de imagem).
#
# `cache_user_group_ids` (grupo revisado de fora) continua aceito, sozinho ou
# junto com o grupo gerenciado.

variable "cache_app_users" {
  description = "Usuários RBAC da aplicação: { nome = { access_string, url_secret_arn } }. O nome vira user_name no Valkey e sufixo do user_id; url_secret_arn recebe a REDIS_URL completa (write-only)."
  type = map(object({
    access_string  = string
    url_secret_arn = string
  }))
  default = {}
  validation {
    condition     = alltrue([for name, user in var.cache_app_users : can(regex("^[a-z][a-z0-9-]{1,20}$", name)) && name != "default"])
    error_message = "Nome do usuário: minúsculas, dígitos e hífen, até 21 caracteres, nunca 'default'."
  }
  validation {
    condition     = alltrue([for user in values(var.cache_app_users) : can(regex("^arn:aws:secretsmanager:sa-east-1:[0-9]{12}:secret:.+$", user.url_secret_arn))])
    error_message = "url_secret_arn precisa ser o ARN de um segredo do Secrets Manager em sa-east-1."
  }
  validation {
    condition     = alltrue([for user in values(var.cache_app_users) : startswith(user.access_string, "on ") && !strcontains(user.access_string, "nopass")])
    error_message = "Usuário de aplicação nasce ligado e com senha (access_string começa com 'on ' e nunca usa nopass)."
  }
}

variable "cache_credentials_version" {
  description = "Versão das senhas write-only do Valkey. Incrementar rotaciona senhas e REDIS_URL."
  type        = number
  default     = 1
  validation {
    condition     = var.cache_credentials_version >= 1 && floor(var.cache_credentials_version) == var.cache_credentials_version
    error_message = "Versão inteira a partir de 1."
  }
}

locals {
  cache_rbac_managed = var.cache_enabled && length(var.cache_app_users) > 0
  cache_user_groups  = setunion(var.cache_user_group_ids, local.cache_rbac_managed ? [aws_elasticache_user_group.this[0].user_group_id] : [])

  # Senhas: dois UUIDv4 sem hífen (64 hex, 244 bits do crypto/rand do
  # Terraform). Um local é avaliado UMA vez por execução, então usuário e
  # REDIS_URL recebem o mesmo valor; ele só entra em atributos write-only,
  # nunca no state nem no plan (no plan fica "known after apply"). Não é um
  # recurso efêmero do provider porque o mock_provider dos testes ainda não
  # suporta efêmeros, e um provider novo (random) mexeria em todos os locks.
  cache_default_password = "${replace(uuid(), "-", "")}${replace(uuid(), "-", "")}"
  cache_app_passwords    = { for name in keys(var.cache_app_users) : name => "${replace(uuid(), "-", "")}${replace(uuid(), "-", "")}" }
}

resource "aws_elasticache_user" "default" {
  count                = local.cache_rbac_managed ? 1 : 0
  user_id              = "chico-${var.env}-default"
  user_name            = "default"
  engine               = "valkey"
  access_string        = "off -@all"
  passwords_wo         = local.cache_default_password
  passwords_wo_version = var.cache_credentials_version
}

resource "aws_elasticache_user" "app" {
  for_each             = local.cache_rbac_managed ? var.cache_app_users : {}
  user_id              = "chico-${var.env}-${each.key}"
  user_name            = each.key
  engine               = "valkey"
  access_string        = each.value.access_string
  passwords_wo         = local.cache_app_passwords[each.key]
  passwords_wo_version = var.cache_credentials_version
}

resource "aws_elasticache_user_group" "this" {
  count         = local.cache_rbac_managed ? 1 : 0
  user_group_id = "chico-${var.env}"
  engine        = "valkey"
  user_ids      = concat([aws_elasticache_user.default[0].user_id], [for user in aws_elasticache_user.app : user.user_id])
}

resource "aws_secretsmanager_secret_version" "cache_url" {
  for_each                 = local.cache_rbac_managed ? var.cache_app_users : {}
  secret_id                = each.value.url_secret_arn
  secret_string_wo         = "rediss://${each.key}:${local.cache_app_passwords[each.key]}@${aws_elasticache_replication_group.this[0].primary_endpoint_address}:6379/0"
  secret_string_wo_version = var.cache_credentials_version
  # A senha só vale depois que o usuário existe E está no grupo do cluster.
  depends_on = [aws_elasticache_user.app, aws_elasticache_replication_group.this]
}

output "cache_url_secret_ids" {
  description = "Segredo que recebe a REDIS_URL de cada usuário RBAC gerenciado (sem valor: write-only)."
  value       = { for name, version in aws_secretsmanager_secret_version.cache_url : name => version.secret_id }
}
