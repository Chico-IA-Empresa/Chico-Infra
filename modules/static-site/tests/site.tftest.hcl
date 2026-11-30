mock_provider "aws" {}

variables {
  env             = "uat"
  name            = "bonus"
  domain_name     = "bonus.example.invalid"
  account_id      = "123456789012"
  certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-000000000000"
}

run "private_bucket_behind_cloudfront" {
  command = plan
  assert {
    condition     = aws_s3_bucket.this.bucket == "chico-uat-site-bonus-123456789012" && aws_s3_bucket.this.force_destroy
    error_message = "Bucket com nome por ambiente/site/conta; em UAT pode ser apagado com o conteúdo (reconstruível)."
  }
  assert {
    condition     = aws_s3_bucket_public_access_block.this.block_public_acls && aws_s3_bucket_public_access_block.this.block_public_policy && aws_s3_bucket_public_access_block.this.restrict_public_buckets
    error_message = "Bucket nunca público: só o CloudFront lê (OAC)."
  }
  assert {
    condition     = aws_cloudfront_origin_access_control.this.signing_behavior == "always" && aws_cloudfront_origin_access_control.this.origin_access_control_origin_type == "s3"
    error_message = "Origem S3 assinada por OAC."
  }
}

run "https_with_alias_and_us_east_1_certificate" {
  command = plan
  assert {
    condition     = aws_cloudfront_distribution.this.aliases == toset(["bonus.example.invalid"]) && aws_cloudfront_distribution.this.default_root_object == "index.html"
    error_message = "Distribuição atende o domínio do site e serve index.html na raiz."
  }
  assert {
    condition     = one(aws_cloudfront_distribution.this.default_cache_behavior).viewer_protocol_policy == "redirect-to-https"
    error_message = "HTTP redireciona para HTTPS."
  }
  assert {
    condition     = one(aws_cloudfront_distribution.this.viewer_certificate).minimum_protocol_version == "TLSv1.2_2021" && one(aws_cloudfront_distribution.this.viewer_certificate).ssl_support_method == "sni-only"
    error_message = "TLS 1.2+ com SNI."
  }
  assert {
    condition     = one(aws_cloudfront_distribution.this.viewer_certificate).acm_certificate_arn == var.certificate_arn
    error_message = "Distribuição usa o certificado us-east-1 recebido."
  }
}

run "router_redirects_inicio_and_falls_back_to_index" {
  command = plan
  assert {
    condition     = strcontains(aws_cloudfront_function.router.code, "[\"/inicio\"]") && strcontains(aws_cloudfront_function.router.code, "request.uri = '/index.html'")
    error_message = "Função redireciona /inicio e manda rotas sem extensão para o index.html."
  }
  assert {
    condition     = length([for e in aws_cloudfront_distribution.this.custom_error_response : e if e.response_page_path == "/index.html" && e.response_code == 200]) == 2
    error_message = "403/404 do S3 caem no app (index.html, 200)."
  }
}

run "custom_redirects" {
  command = plan
  variables { redirect_paths = ["/inicio", "/home"] }
  assert {
    condition     = strcontains(aws_cloudfront_function.router.code, "[\"/inicio\",\"/home\"]")
    error_message = "Lista de redirects vem da variável."
  }
}

run "reject_bad_domain" {
  command = plan
  variables { domain_name = "https://Bonus.example/" }
  expect_failures = [var.domain_name]
}

run "reject_dev" {
  command = plan
  variables { env = "dev" }
  expect_failures = [var.env]
}

run "reject_certificate_outside_us_east_1" {
  command = plan
  variables { certificate_arn = "arn:aws:acm:sa-east-1:123456789012:certificate/00000000-0000-0000-0000-000000000000" }
  expect_failures = [var.certificate_arn]
}
