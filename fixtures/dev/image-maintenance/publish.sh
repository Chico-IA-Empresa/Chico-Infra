#!/bin/bash
# Publica no ECR as imagens que ACABARAM de passar no review.sh, no mesmo daemon Docker.
# Roda só depois do build e do scan, com a role ci-build-dev; nunca reconstrói nada.
set -Eeuo pipefail
umask 077
test "${CHICO_SYNTHETIC_ONLY:-}" = true
[[ "${AWS_ACCOUNT_ID:-}" =~ ^[0-9]{12}$ ]]
[[ "${GITHUB_SHA:-}" =~ ^[a-f0-9]{40}$ ]]
task_here=$(cd -- "$(dirname -- "$0")" && pwd)
task_root=$(cd -- "$task_here/../../.." && pwd)
task_evidence="$RUNNER_TEMP/fixture-image-maintenance-evidence"
test -f "$task_evidence/summary.json"
jq -e '.scansPassed == true and .nativeArm64 == true' "$task_evidence/summary.json" >/dev/null
case "${CHICO_MAINTENANCE_IMAGES:-all}" in
  postgres) task_images=(postgres) ;;
  caddy) task_images=(caddy) ;;
  all) task_images=(postgres caddy) ;;
  *) printf 'Unsupported maintenance selection\n' >&2; exit 1 ;;
esac
task_registry="$AWS_ACCOUNT_ID.dkr.ecr.sa-east-1.amazonaws.com"
test "$(aws sts get-caller-identity --query Account --output text)" = "$AWS_ACCOUNT_ID"
[[ "$(aws sts get-caller-identity --query Arn --output text)" == arn:aws:sts::$AWS_ACCOUNT_ID:assumed-role/ci-build-dev/* ]]
test "$(aws ecr get-registry-scanning-configuration --region sa-east-1 --query scanningConfiguration.scanType --output text)" = BASIC
task_docker_config=$(mktemp -d)
export DOCKER_CONFIG="$task_docker_config"
trap 'rm -rf -- "$task_docker_config"' EXIT
aws ecr get-login-password --region sa-east-1 | docker login --username AWS --password-stdin "$task_registry" >/dev/null 2>&1
task_tag="fixture-$GITHUB_SHA"
task_results='[]'
for task_name in "${task_images[@]}"; do
  task_repo="chico-dev-$task_name"
  task_local="chico-fixture-maintenance-$task_name:$GITHUB_SHA"
  test "$(aws ecr describe-repositories --region sa-east-1 --repository-names "$task_repo" --query 'repositories[0].imageTagMutability' --output text)" = IMMUTABLE
  task_id=$(docker image inspect --format '{{.Id}}' "$task_local")
  if aws ecr describe-images --region sa-east-1 --repository-name "$task_repo" --image-ids "imageTag=$task_tag" >/dev/null 2>&1; then
    printf 'Tag %s already in %s: comparing, not pushing\n' "$task_tag" "$task_repo"
  else
    docker tag "$task_local" "$task_registry/$task_repo:$task_tag"
    docker push "$task_registry/$task_repo:$task_tag" > "$task_docker_config/push.log" 2>&1
  fi
  task_digest=$(aws ecr describe-images --region sa-east-1 --repository-name "$task_repo" --image-ids "imageTag=$task_tag" --query 'imageDetails[0].imageDigest' --output text)
  [[ "$task_digest" =~ ^sha256:[a-f0-9]{64}$ ]]
  aws ecr batch-get-image --region sa-east-1 --repository-name "$task_repo" --image-ids "imageDigest=$task_digest" \
    --accepted-media-types application/vnd.oci.image.manifest.v1+json application/vnd.docker.distribution.manifest.v2+json \
    --query 'images[0].imageManifest' --output text > "$task_docker_config/manifest.json"
  python3 "$task_root/scripts/verify-fixture-publication.py" "$task_id" "$task_docker_config/manifest.json" > /dev/null
  task_accepted=false
  for task_attempt in $(seq 1 24); do
    if aws ecr describe-image-scan-findings --region sa-east-1 --repository-name "$task_repo" --image-id "imageDigest=$task_digest" > "$task_docker_config/scan.json" 2>/dev/null; then
      if test "$(jq -r .imageScanStatus.status "$task_docker_config/scan.json")" = COMPLETE; then
        jq -e '.imageScanFindings.findingSeverityCounts | type == "object"' "$task_docker_config/scan.json" >/dev/null
        test "$(jq '.imageScanFindings.findingSeverityCounts.CRITICAL // 0' "$task_docker_config/scan.json")" = 0
        task_accepted=true
        break
      fi
    fi
    sleep 5
  done
  test "$task_accepted" = true
  task_results=$(jq -c --arg r "$task_repo" --arg d "$task_digest" --arg t "$task_tag" '. + [{repository:$r,digest:$d,tag:$t}]' <<< "$task_results")
done
jq -n --argjson images "$task_results" '{imagesPublished:true,hostPullApproved:false,fixtureInstalled:false,images:$images}' > "$task_evidence/publish-summary.json"
cat "$task_evidence/publish-summary.json"
