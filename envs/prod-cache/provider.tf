# Root separado SÓ do cache (Valkey) de produção. O banco e a chave de dados de
# produção continuam em envs/prod; aqui nada deles é gerenciado nem lido além do
# que entra como variável. Motivo: envs/prod precisa dos tfvars originais para
# planejar o RDS sem diff, e o plano do cache arrastava a chave KMS de dados.
provider "aws" {
  region              = "sa-east-1"
  allowed_account_ids = [var.account_id]
  default_tags {
    tags = { project = "chicoai", env = "prod", owner = var.owner, "cost-center" = var.cost_center, "managed-by" = "terraform" }
  }
}
module "funding" {
  source     = "../../modules/funding"
  enabled    = var.provision_enabled
  account_id = var.account_id
  approval   = var.credit_approval
}
