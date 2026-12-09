mock_provider "aws" {}

run "dev_fixture_repositories_are_immutable_and_scanned" {
  command = plan
  assert {
    condition     = contains(keys(aws_ecr_repository.this), "chico-dev-postgres") && contains(keys(aws_ecr_repository.this), "chico-dev-caddy") && length(aws_ecr_repository.this) == 5
    error_message = "Além dos três da aplicação, só chico-dev-postgres e chico-dev-caddy."
  }
  assert {
    condition     = alltrue([for r in aws_ecr_repository.this : r.image_tag_mutability == "IMMUTABLE" && r.image_scanning_configuration[0].scan_on_push && !r.force_delete])
    error_message = "Todo repositório fica IMMUTABLE, com scan ao enviar e sem force_delete."
  }
}
