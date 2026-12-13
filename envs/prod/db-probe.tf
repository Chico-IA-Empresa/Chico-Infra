# Host temporário de CONSULTA ao banco de Prod. Default off; nada entra no state
# além de IDs. Lease de até 4 h dentro da revisão de custos vigente.
variable "db_probe_enabled" {
  type    = bool
  default = false
}
variable "db_probe" {
  description = "Reviewed inputs; key_arn is the existing Prod data key, explicit so the probe never depends on (or drags into its plan) the recovery foundation; secret_arns is explicit: the read-only probe role secret, plus the RDS master only in the one-time bootstrap window."
  type = object({
    ami_id         = string
    not_before_utc = string
    expires_at_utc = string
    secret_arns    = set(string)
    key_arn        = string
  })
  default = null
}
resource "terraform_data" "db_probe_readiness" {
  count = var.provision_enabled && var.db_probe_enabled ? 1 : 0
  lifecycle {
    precondition {
      condition     = local.rds_enabled && var.db_probe != null
      error_message = "The probe requires the managed private RDS target and reviewed inputs."
    }
    precondition {
      condition     = try(timecmp(var.db_probe.expires_at_utc, "${var.credit_approval.expires_on}T00:00:00Z") <= 0, false)
      error_message = "The complete probe lease must fit inside the current funding review."
    }
  }
}
module "db_probe" {
  count                 = var.provision_enabled && var.db_probe_enabled ? 1 : 0
  source                = "../../modules/db-probe"
  account_id            = var.account_id
  ami_id                = var.db_probe.ami_id
  vpc_id                = module.network[0].vpc_id
  subnet_id             = module.network[0].public_subnet_ids[0]
  rds_security_group_id = module.network[0].security_group_ids["rds"]
  key_arn               = var.db_probe.key_arn
  secret_arns           = var.db_probe.secret_arns
  not_before_utc        = var.db_probe.not_before_utc
  expires_at_utc        = var.db_probe.expires_at_utc
  depends_on            = [module.funding, terraform_data.db_probe_readiness]
}
output "db_probe_instance_id" { value = try(module.db_probe[0].instance_id, null) }
