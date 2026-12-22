variable "import_elb_5xx_alarm" {
  description = "Traz o alarme criado à mão (chico-prod-alb-elb-5xx) para o state. Desligue só em teste com provider mock, que não suporta import."
  type        = bool
  default     = true
}

# Recursos criados à mão em produção, trazidos para o Terraform sem recriar.
# O import é idempotente: depois do primeiro apply o recurso já está no state.

# Alarme do balanceador (502/503/504), criado em 2026-12-17 depois da queda do
# RDS database-1. Mesmos valores do alarme vivo; o plano deve mostrar no máximo
# a descrição trocando.
# Só existe alvo quando a API está ligada (o módulo alb tem count 0 sem ela).
import {
  for_each = var.import_elb_5xx_alarm && var.provision_enabled && var.api_enabled ? { alarm = "chico-prod-alb-elb-5xx" } : {}
  to       = module.app_stack.module.alb[0].aws_cloudwatch_metric_alarm.elb_5xx
  id       = each.value
}
