variable "account_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Informar ID real da conta destinatária dos créditos."
  }
}
variable "owner" { type = string }
variable "cost_center" { type = string }
variable "provision_enabled" {
  type    = bool
  default = false
}
variable "credit_approval" {
  type    = object({ account_id = string, evidence_reference = string, reviewed_on = string, expires_on = string, all_charges_covered = bool, shutdown_reserve_confirmed = bool })
  default = null
}
variable "subnet_ids" {
  description = "Subnets de dados de produção (saída do modules/network de envs/prod)."
  type        = list(string)
}
variable "cache_sg_id" {
  description = "Security group do cache de produção (envs/prod, network)."
  type        = string
}
variable "availability_zone" { type = string }
variable "valkey_version" { type = string }
variable "cache_app_users" {
  type = map(object({
    access_string = string
    url_secret    = string
  }))
}
variable "cache_credentials_version" {
  type    = number
  default = 1
}
variable "alarm_topic_arns" {
  type    = list(string)
  default = []
}
