# Identidades OIDC que publicam a versão web dos apps nos betas da UAT
# (bonus.* e cash.*: S3 + CloudFront, envs/uat/app-sites.tf). Uma role por app, cada
# uma só escreve no bucket do próprio site e só invalida a própria distribuição.
# Não há state, SSM, ECS, ECR nem segredos. Este root concede a policy; module.oidc
# cria a role com trust exato no Environment beta-uat do repositório do app.
# Bonus-Score e Score-cash usam subject IMUTÁVEL do GitHub (ids numéricos de org e
# repositório, imune a renomear/recriar o repo): o subject exato fica fixo aqui e
# precisa ser repetido em verified_oidc_subjects (revisão explícita do valor).
variable "app_beta_ci" {
  description = "Null deixa as policies ausentes. As roles vêm dos bindings ci-publish-beta-bonus-uat e ci-publish-beta-cash-uat em oidc_bindings. distribution_ids = id da distribuição CloudFront de cada site (output app_sites do env uat)."
  type = object({
    review_reference = string
    distribution_ids = map(string)
  })
  default = null
  validation {
    condition = var.app_beta_ci == null ? true : (
      length(trimspace(var.app_beta_ci.review_reference)) > 0 &&
      !strcontains(var.app_beta_ci.review_reference, "\n") &&
      toset(keys(var.app_beta_ci.distribution_ids)) == toset(["bonus", "cash"]) &&
      alltrue([for id in values(var.app_beta_ci.distribution_ids) : can(regex("^[A-Z0-9]{10,20}$", id))])
    )
    error_message = "Referência de revisão não secreta e distribution_ids exatamente para bonus e cash (ids CloudFront)."
  }
}

locals {
  app_beta_ci_enabled = var.provision_enabled && var.app_beta_ci != null
  app_beta_ci_sites = {
    bonus = {
      role    = "ci-publish-beta-bonus-uat", repository = "Chico-IA-Empresa/Bonus-Score"
      subject = "repo:Chico-IA-Empresa@261416008/Bonus-Score@1439048192:environment:beta-uat"
    }
    cash = {
      role    = "ci-publish-beta-cash-uat", repository = "Chico-IA-Empresa/Score-cash"
      subject = "repo:Chico-IA-Empresa@261416008/Score-cash@1416890829:environment:beta-uat"
    }
  }
  app_beta_ci_environment = "beta-uat"
}

resource "aws_iam_policy" "app_beta_ci" {
  for_each = local.app_beta_ci_enabled ? local.app_beta_ci_sites : {}
  name     = "chico-uat-beta-publish-${each.key}"
  path     = "/chico/shared/"
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["s3:ListBucket"], Resource = "arn:aws:s3:::chico-uat-site-${each.key}-${var.account_id}" },
    { Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"], Resource = "arn:aws:s3:::chico-uat-site-${each.key}-${var.account_id}/*" },
    { Effect = "Allow", Action = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"], Resource = "arn:aws:cloudfront::${var.account_id}:distribution/${var.app_beta_ci.distribution_ids[each.key]}" }
  ] })
  lifecycle {
    precondition {
      condition = try(
        var.oidc_bindings[each.value.role].scope == "uat" &&
        var.oidc_bindings[each.value.role].repository == each.value.repository &&
        var.oidc_bindings[each.value.role].environment == local.app_beta_ci_environment &&
        !var.oidc_bindings[each.value.role].writable_state &&
        !var.oidc_bindings[each.value.role].state_access &&
        lookup(var.verified_oidc_subjects, each.value.role, "repo:${each.value.repository}:environment:${local.app_beta_ci_environment}") == each.value.subject,
      false)
      error_message = "ci-publish-beta-*-uat exige o repositório do app, Environment beta-uat, scope uat, nenhum acesso a state e o subject imutável exato em verified_oidc_subjects."
    }
  }
  depends_on = [module.funding]
}

resource "aws_iam_role_policy_attachment" "app_beta_ci" {
  for_each   = local.app_beta_ci_enabled ? local.app_beta_ci_sites : {}
  role       = each.value.role
  policy_arn = aws_iam_policy.app_beta_ci[each.key].arn
  depends_on = [module.oidc]
}

output "app_beta_ci_review" {
  value = local.app_beta_ci_enabled ? {
    review_reference = var.app_beta_ci.review_reference
    sites = { for k, v in local.app_beta_ci_sites : k => {
      role_arn        = lookup(module.oidc[0].roles, v.role, null)
      subject         = v.subject
      bucket          = "chico-uat-site-${k}-${var.account_id}"
      distribution_id = var.app_beta_ci.distribution_ids[k]
    } }
    state_access = false
  } : null
}
