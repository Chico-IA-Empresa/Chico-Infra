# Publicação dos betas web dos apps por OIDC

`envs/shared/app-beta-ci.tf` dá ao workflow `beta-web.yml` de cada app
(Bonus-Score e Score-cash) uma identidade própria que **só publica o site do
próprio beta** na UAT: `s3:ListBucket/GetObject/PutObject/DeleteObject` no bucket
`chico-uat-site-<app>-<conta>` e `cloudfront:CreateInvalidation/GetInvalidation`
na distribuição desse site. Sem state, SSM, ECS, ECR nem segredos; cada role
não enxerga o bucket do outro app.

## Como ligar (inputs privados do Shared)

Os ids de distribuição saem do env `uat` (`terraform output app_sites`).

```hcl
app_beta_ci = {
  review_reference = "referencia-nao-secreta-da-revisao"
  distribution_ids = { bonus = "<id CloudFront do bonus.*>", cash = "<id CloudFront do cash.*>" }
}
# Acrescentar ao map oidc_bindings existente, sem substituí-lo:
ci-publish-beta-bonus-uat = {
  scope = "uat", repository = "Chico-IA-Empresa/Bonus-Score"
  environment = "beta-uat", writable_state = false, state_access = false
}
ci-publish-beta-cash-uat = {
  scope = "uat", repository = "Chico-IA-Empresa/Score-cash"
  environment = "beta-uat", writable_state = false, state_access = false
}
```

Os dois repositórios usam **subject imutável** do GitHub (ids numéricos). Confira o
valor em `gh api repos/<org>/<repo>/actions/oidc/customization/sub` e repita o subject
exato em `verified_oidc_subjects` (o `.tf` recusa qualquer outro):

```hcl
verified_oidc_subjects = {
  ci-publish-beta-bonus-uat = "repo:Chico-IA-Empresa@261416008/Bonus-Score@1439048192:environment:beta-uat"
  ci-publish-beta-cash-uat  = "repo:Chico-IA-Empresa@261416008/Score-cash@1416890829:environment:beta-uat"
}
```

Delta esperado: seis criações (2 roles, 2 policies, 2 attachments). A precondition
recusa outro repositório, outro Environment, scope diferente de `uat`, acesso a
state e subject customizado divergente de
o subject imutável acima. Saída para conferir:
`app_beta_ci_review` (role_arn, bucket e distribution_id de cada site).

## Do lado de cada app (Bonus-Score e Score-cash)

1. Criar o Environment `beta-uat`, restrito à branch `main`.
2. Variáveis de repositório (o `if` do job não enxerga as de Environment):
   `AWS_BETA_ROLE_ARN` (`app_beta_ci_review.sites.<app>.role_arn`),
   `AWS_BETA_BUCKET` e `AWS_BETA_DISTRIBUTION_ID`.
3. Sem `AWS_BETA_ROLE_ARN` o job `publish` é pulado, não falha. Para publicar
   sem esperar um merge: Actions → beta-web → Run workflow.

## Limites

- O subject limita repositório e Environment, não o arquivo YAML. A proteção do
  Environment (só `main`) é o que impede uma branch qualquer de publicar.
- `DeleteObject` é necessário para o `s3 sync --delete`; quem chega a esta role
  pode trocar o conteúdo do beta (UAT), nada além disso.
- O workflow aponta o beta para a API da UAT (`api-uat.generatorinnovation.com`);
  produção não passa por aqui.
