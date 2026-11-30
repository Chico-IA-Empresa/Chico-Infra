# Site estático (SPA) em S3 privado com CloudFront na frente.
#
# Feito para a versão web dos apps (BonusScore, ScoreCash): `expo export
# --platform web` gera HTML/JS estáticos, publicados no bucket por `aws s3 sync`
# (fora do Terraform: o conteúdo é do app, não da infra). O bucket só aceita
# leitura do CloudFront (OAC); nada é público.
#
# O certificado do CloudFront precisa estar em us-east-1 e JÁ emitido: ele é
# criado no root (provider aws.us_east_1) e chega aqui só pelo ARN. Assim o
# módulo tem um provider só e o `terraform validate` isolado da CI continua
# funcionando (módulo com configuration_aliases não valida sozinho).
#
# A função de viewer-request faz duas coisas:
# - redirect_paths: caminhos que voltam com 302 para "/" (ex.: /inicio, que é a
#   tela inicial do site Next e não existe nos apps);
# - fallback de SPA: caminho sem extensão vira /index.html, e o expo-router
#   resolve a rota no navegador.

variable "env" {
  type = string
  validation {
    condition     = contains(["uat", "prod"], var.env)
    error_message = "Sites estáticos só em UAT/Prod."
  }
}
variable "name" {
  description = "Nome curto do site (ex.: bonus, cash). Entra no nome do bucket e da distribuição."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.name))
    error_message = "Nome do site: minúsculas, dígitos e hífen, até 21 caracteres."
  }
}
variable "domain_name" {
  type = string
  validation {
    condition     = can(regex("^([a-z0-9-]+\\.)+[a-z]{2,}$", var.domain_name))
    error_message = "Domínio do site em minúsculas, sem esquema nem barra."
  }
}
variable "account_id" { type = string }
variable "certificate_arn" {
  description = "Certificado ACM EMITIDO em us-east-1 para domain_name (CloudFront só aceita us-east-1)."
  type        = string
  validation {
    condition     = can(regex("^arn:aws:acm:us-east-1:[0-9]{12}:certificate/[0-9a-f-]+$", var.certificate_arn))
    error_message = "ARN de certificado ACM em us-east-1."
  }
}
variable "redirect_paths" {
  description = "Caminhos exatos que redirecionam (302) para a raiz."
  type        = list(string)
  default     = ["/inicio"]
  validation {
    condition     = alltrue([for p in var.redirect_paths : can(regex("^/[A-Za-z0-9/_-]+$", p))])
    error_message = "Caminhos absolutos simples (letras, dígitos, / _ -)."
  }
}
variable "price_class" {
  description = "PriceClass_All inclui os pontos de presença da América do Sul (PriceClass_100 não)."
  type        = string
  default     = "PriceClass_All"
}

locals {
  site_name   = "chico-${var.env}-site-${var.name}"
  bucket_name = "chico-${var.env}-site-${var.name}-${var.account_id}"
  # IDs das políticas gerenciadas da AWS (iguais em todas as contas).
  caching_optimized_policy_id = "658327ea-f89d-4fab-a63d-7e88639e58f6"
  security_headers_policy_id  = "67f7725c-6f97-4210-82d7-5512b31e9d03"
}

# ── Bucket ──────────────────────────────────────────────────────────────────

resource "aws_s3_bucket" "this" {
  bucket = local.bucket_name
  # Conteúdo reconstruível a partir do build do app: UAT pode apagar com objetos.
  force_destroy = var.env == "uat"
  tags          = { Name = local.site_name, site = var.domain_name }
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket                  = aws_s3_bucket.this.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id
  rule { object_ownership = "BucketOwnerEnforced" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_policy" "this" {
  bucket = aws_s3_bucket.this.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    {
      Sid       = "CloudFrontReadOnly", Effect = "Allow", Principal = { Service = "cloudfront.amazonaws.com" },
      Action    = "s3:GetObject", Resource = "${aws_s3_bucket.this.arn}/*",
      Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.this.arn } }
    },
    { Sid = "RequireTLS", Effect = "Deny", Principal = "*", Action = "s3:*", Resource = [aws_s3_bucket.this.arn, "${aws_s3_bucket.this.arn}/*"], Condition = { Bool = { "aws:SecureTransport" = "false" } } }
  ] })
  depends_on = [aws_s3_bucket_public_access_block.this]
}

# ── CloudFront ──────────────────────────────────────────────────────────────

resource "aws_cloudfront_origin_access_control" "this" {
  name                              = local.site_name
  description                       = "Leitura do bucket ${local.bucket_name}"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_function" "router" {
  name    = local.site_name
  runtime = "cloudfront-js-2.0"
  comment = "Redirects fixos e fallback de SPA do ${var.domain_name}"
  publish = true
  code = templatefile("${path.module}/router.js.tftpl", {
    redirect_paths = jsonencode(var.redirect_paths)
  })
}

resource "aws_cloudfront_distribution" "this" {
  enabled             = true
  is_ipv6_enabled     = true
  http_version        = "http2and3"
  comment             = local.site_name
  aliases             = [var.domain_name]
  default_root_object = "index.html"
  price_class         = var.price_class

  origin {
    origin_id                = "s3"
    domain_name              = aws_s3_bucket.this.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.this.id
  }

  default_cache_behavior {
    target_origin_id           = "s3"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD", "OPTIONS"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_optimized_policy_id
    response_headers_policy_id = local.security_headers_policy_id

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.router.arn
    }
  }

  # Arquivo ausente (ex.: rota profunda com ponto no nome) cai no app, que mostra
  # a própria tela de "não encontrado".
  custom_error_response {
    error_code            = 403
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 10
  }
  custom_error_response {
    error_code            = 404
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 10
  }

  restrictions {
    geo_restriction { restriction_type = "none" }
  }

  viewer_certificate {
    acm_certificate_arn      = var.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  tags = { Name = local.site_name, site = var.domain_name }
}

# ── Saídas ──────────────────────────────────────────────────────────────────

output "bucket_name" { value = aws_s3_bucket.this.bucket }
output "distribution_id" { value = aws_cloudfront_distribution.this.id }
output "distribution_domain_name" {
  description = "Alvo do CNAME do site no DNS externo."
  value       = aws_cloudfront_distribution.this.domain_name
}
