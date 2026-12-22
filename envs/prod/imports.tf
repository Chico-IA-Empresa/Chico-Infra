# Recursos criados à mão em produção, trazidos para o Terraform sem recriar.
# O import é idempotente: depois do primeiro apply o recurso já está no state.

# Alarme do balanceador (502/503/504), criado em 2026-12-17 depois da queda do
# RDS database-1. Mesmos valores do alarme vivo; o plano deve mostrar no máximo
# a descrição trocando.
import {
  to = module.app_stack.module.alb[0].aws_cloudwatch_metric_alarm.elb_5xx
  id = "chico-prod-alb-elb-5xx"
}
