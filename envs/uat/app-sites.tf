# Versão web dos apps (BonusScore, ScoreCash) como sites estáticos: S3 privado +
# CloudFront (modules/static-site). Independente do ALB: o site Next da ChicoIA
# continua no serviço "frontend" (web_host_names).
#
# Ordem com DNS externo (GoDaddy):
# 1. apply: cria o certificado de cada site em us-east-1 e ESPERA a emissão;
#    publique os CNAMEs de `app_sites.<site>.certificate_validation_records`
#    (se o nome já foi validado nesta conta em outra região, o ACM reaproveita
#    o CNAME e a emissão sai em segundos);
# 2. no DNS, CNAME do site -> `app_sites.<site>.distribution_domain_name`;
# 3. publicar o build: `npx expo export --platform web` no repo do app e
#    `aws s3 sync dist/ s3://<bucket>/ --delete` + invalidação do CloudFront.

variable "app_sites" {
  description = "Sites estáticos dos apps: { nome = domínio }, ex.: { bonus = \"bonus.exemplo.com\" }."
  type        = map(string)
  default     = {}
}

locals {
  app_sites = var.provision_enabled ? var.app_sites : {}
}

resource "aws_acm_certificate" "app_site" {
  for_each          = local.app_sites
  provider          = aws.us_east_1
  domain_name       = each.value
  validation_method = "DNS"
  key_algorithm     = "RSA_2048"
  tags              = { Name = "chico-uat-site-${each.key}" }

  options {
    certificate_transparency_logging_preference = "ENABLED"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# DNS externo: nenhum registro gerenciado aqui; só espera o ACM emitir.
resource "aws_acm_certificate_validation" "app_site" {
  for_each        = local.app_sites
  provider        = aws.us_east_1
  certificate_arn = aws_acm_certificate.app_site[each.key].arn
}

module "app_site" {
  for_each        = local.app_sites
  source          = "../../modules/static-site"
  env             = "uat"
  name            = each.key
  domain_name     = each.value
  account_id      = var.account_id
  certificate_arn = aws_acm_certificate_validation.app_site[each.key].certificate_arn
  depends_on      = [module.funding]
}

output "app_sites" {
  value = {
    for name, domain in local.app_sites : name => {
      domain                   = domain
      bucket                   = module.app_site[name].bucket_name
      distribution_id          = module.app_site[name].distribution_id
      distribution_domain_name = module.app_site[name].distribution_domain_name
      certificate_validation_records = {
        for dvo in aws_acm_certificate.app_site[name].domain_validation_options : dvo.domain_name => {
          name  = dvo.resource_record_name
          type  = dvo.resource_record_type
          value = dvo.resource_record_value
        }
      }
    }
  }
}
