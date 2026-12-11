#!/bin/bash
# Disposable native ARM64 maintenance build. No AWS, ECR publication or host.
set -Eeuo pipefail
umask 077
test "$(uname -m)" = aarch64
docker info >/dev/null
task_here=$(cd -- "$(dirname -- "$0")" && pwd)
task_root=$(cd -- "$task_here/../../.." && pwd)
task_work="$RUNNER_TEMP/fixture-image-maintenance-work"
task_evidence="$RUNNER_TEMP/fixture-image-maintenance-evidence"
mkdir -m 0700 "$task_work" "$task_evidence"
mkdir -m 0700 "$task_work/go" "$task_work/gosu" "$task_work/context" "$task_work/trivy" "$task_work/docker"
task_name=setup
task_stage=prepare
stage_event() {
  task_name="$1"
  task_stage="$2"
  printf '{"image":"%s","stage":"%s"}\n' "$task_name" "$task_stage" >> "$task_evidence/progress.jsonl"
}
record_failure() {
  task_exit=$?
  trap - ERR
  printf '{"image":"%s","stage":"%s","exitCode":%d}\n' "$task_name" "$task_stage" "$task_exit" > "$task_evidence/failure-summary.json"
  exit "$task_exit"
}
trap record_failure ERR
stage_event setup go-sdk
export DOCKER_CONFIG="$task_work/docker" GOENV=off GOTOOLCHAIN=local GOWORK=off
export GOPATH="$task_work/gopath" GOCACHE="$task_work/gocache" CGO_ENABLED=0 GOOS=linux GOARCH=arm64
export GOPROXY=https://proxy.golang.org GOSUMDB=sum.golang.org
curl --fail --location --retry 3 --proto '=https' --tlsv1.2 https://go.dev/dl/go1.27.3.linux-arm64.tar.gz -o "$task_work/go.tar.gz"
echo "a06e99309dbcbdca1a8ccd2282c3ee146e55930886e26b4f1193269587165f49  $task_work/go.tar.gz" | sha256sum -c -
tar -xzf "$task_work/go.tar.gz" --strip-components=1 -C "$task_work/go"
stage_event setup gosu-source
curl --fail --location --retry 3 --proto '=https' --tlsv1.2 https://codeload.github.com/tianon/gosu/tar.gz/29b939aa5bd4dc588af765b8248f6e39150d2565 -o "$task_work/gosu.tar.gz"
echo "2b70da8a5480fafedc16bb1fc91b572f064d03df736cbd91a616af2f1b66ab51  $task_work/gosu.tar.gz" | sha256sum -c -
tar -xzf "$task_work/gosu.tar.gz" --strip-components=1 -C "$task_work/gosu"
stage_event setup gosu-module-maintenance
unset GOPRIVATE GONOSUMDB GONOPROXY
(cd "$task_work/gosu" && "$task_work/go/bin/go" get golang.org/x/sys@v0.44.0)
test "$(cd "$task_work/gosu" && "$task_work/go/bin/go" list -m -f '{{.Version}}' golang.org/x/sys)" = v0.44.0
test "$(cd "$task_work/gosu" && "$task_work/go/bin/go" list -m -f '{{.Version}}' github.com/moby/sys/user)" = v0.4.1
(cd "$task_work/gosu" && "$task_work/go/bin/go" mod verify) > "$task_evidence/gosu-module-verification.txt"
(cd "$task_work/gosu" && "$task_work/go/bin/go" list -m -json all) > "$task_evidence/gosu-modules.json"
cp "$task_work/gosu/go.mod" "$task_evidence/gosu-go.mod"
cp "$task_work/gosu/go.sum" "$task_evidence/gosu-go.sum"
stage_event setup gosu-build
(cd "$task_work/gosu" && "$task_work/go/bin/go" build -mod=readonly -trimpath -ldflags '-s -w' -o "$task_work/context/gosu-arm64" .)
"$task_work/go/bin/go" version -m "$task_work/context/gosu-arm64" > "$task_evidence/gosu-build-info.txt"
sha256sum "$task_work/context/gosu-arm64" > "$task_evidence/gosu-binary.sha256"
stage_event setup scanner
curl --fail --location --retry 3 --proto '=https' --tlsv1.2 https://github.com/aquasecurity/trivy/releases/download/v0.76.1/trivy_0.76.1_Linux-ARM64.tar.gz -o "$task_work/trivy.tar.gz"
echo "e174dff2a6dba5e3ae41f8d0537a6324405bd08132497340304c6b20e0f16a1f  $task_work/trivy.tar.gz" | sha256sum -c -
tar -xzf "$task_work/trivy.tar.gz" -C "$task_work/trivy" trivy
"$task_work/trivy/trivy" --version > "$task_evidence/scanner-version.txt"
: > "$task_work/empty-ignore"
task_all_scans_passed=true
case "${CHICO_MAINTENANCE_IMAGES:-all}" in
  postgres) task_images=(postgres) ;;
  caddy) task_images=(caddy) ;;
  all) task_images=(postgres caddy) ;;
  *) printf 'Unsupported maintenance selection\n' >&2; exit 1 ;;
esac
if [[ " ${task_images[*]} " == *" caddy "* ]]; then
  stage_event caddy source
  mkdir -m 0700 "$task_work/caddy"
  curl --fail --location --retry 3 --proto '=https' --tlsv1.2 https://codeload.github.com/caddyserver/caddy/tar.gz/0d98caea58f794f88e709b1bef2880996a471bca -o "$task_work/caddy.tar.gz"
  echo "7b8de20699ec38a43c97d70dd5347ed8e19d3db96d0c9d76ded020f018cb6e5e  $task_work/caddy.tar.gz" | sha256sum -c -
  tar -xzf "$task_work/caddy.tar.gz" --strip-components=1 -C "$task_work/caddy"
  stage_event caddy module-maintenance
  unset GOPRIVATE GONOSUMDB GONOPROXY
  (cd "$task_work/caddy" && "$task_work/go/bin/go" get github.com/klauspost/compress@v1.20.2 golang.org/x/net@v0.62.0)
  test "$(cd "$task_work/caddy" && "$task_work/go/bin/go" list -m -f '{{.Version}}' github.com/klauspost/compress)" = v1.20.2
  test "$(cd "$task_work/caddy" && "$task_work/go/bin/go" list -m -f '{{.Version}}' golang.org/x/net)" = v0.62.0
  (cd "$task_work/caddy" && "$task_work/go/bin/go" mod verify) > "$task_evidence/caddy-module-verification.txt"
  (cd "$task_work/caddy" && "$task_work/go/bin/go" list -m -json all) > "$task_evidence/caddy-modules.json"
  cp "$task_work/caddy/go.mod" "$task_evidence/caddy-go.mod"
  cp "$task_work/caddy/go.sum" "$task_evidence/caddy-go.sum"
  stage_event caddy binary-build
  (cd "$task_work/caddy/cmd/caddy" && "$task_work/go/bin/go" build -mod=readonly -trimpath -ldflags '-s -w -X github.com/caddyserver/caddy/v2.CustomVersion=v2.11.9' -o "$task_work/context/caddy-arm64" .)
  "$task_work/go/bin/go" version -m "$task_work/context/caddy-arm64" > "$task_evidence/caddy-build-info.txt"
  sha256sum "$task_work/context/caddy-arm64" > "$task_evidence/caddy-binary.sha256"
fi
for task_name in "${task_images[@]}"; do
  task_image="chico-fixture-maintenance-$task_name:$GITHUB_SHA"
  stage_event "$task_name" build
  docker build --platform linux/arm64 --pull --no-cache -f "$task_here/$task_name.Dockerfile" -t "$task_image" "$task_work/context" > "$task_work/$task_name-build-private.log" 2>&1
  stage_event "$task_name" image-inspection
  docker image inspect "$task_image" > "$task_evidence/$task_name-image.json"
  jq -e 'length==1 and .[0].Architecture=="arm64" and .[0].Os=="linux" and ((.[0].Config.OnBuild//[])|length==0)' "$task_evidence/$task_name-image.json" >/dev/null
  stage_event "$task_name" scan
  "$task_work/trivy/trivy" image --image-src docker --platform linux/arm64 --scanners vuln --db-repository ghcr.io/aquasecurity/trivy-db:2 --list-all-pkgs --ignorefile "$task_work/empty-ignore" --ignore-unfixed=false --format json --output "$task_evidence/$task_name-scan.json" "$task_image"
  stage_event "$task_name" scan-verification
  if test "$task_name" = postgres; then
    if ! python3 "$task_root/scripts/verify-fixture-maintenance-scan.py" "$task_evidence/$task_name-scan.json" --require-gosu > "$task_evidence/$task_name-scan-summary.json"; then
      task_all_scans_passed=false
      continue
    fi
    stage_event "$task_name" gosu-version
    docker run --rm --network none --read-only --cap-drop ALL --entrypoint gosu "$task_image" --version > "$task_evidence/gosu-version.txt"
    test "$(cat "$task_evidence/gosu-version.txt")" = '1.20 (go1.27.3 on linux/arm64; gc)'
    stage_event "$task_name" postgres-version
    docker run --rm --network none --read-only --cap-drop ALL --user postgres --entrypoint postgres "$task_image" --version > "$task_evidence/postgres-version.txt"
    stage_event "$task_name" gosu-user-drop
    docker run --rm --network none --entrypoint gosu "$task_image" nobody true
  else
    if ! python3 "$task_root/scripts/verify-fixture-maintenance-scan.py" "$task_evidence/$task_name-scan.json" --require-brotli --require-caddy-rebuild > "$task_evidence/$task_name-scan-summary.json"; then
      task_all_scans_passed=false
      continue
    fi
    stage_event "$task_name" file-capabilities
    docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges --entrypoint getcap "$task_image" /usr/bin/caddy > "$task_evidence/caddy-file-capabilities.txt"
    test ! -s "$task_evidence/caddy-file-capabilities.txt"
    stage_event "$task_name" caddy-version
    docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges --entrypoint caddy "$task_image" version > "$task_evidence/caddy-version.txt"
    grep -q '^v2\.11\.9' "$task_evidence/caddy-version.txt"
  fi
done
stage_event setup completion-check
test "$task_all_scans_passed" = true
stage_event setup complete
printf '{"selection":"%s","nativeArm64":true,"scansPassed":true,"imagesPublished":false,"hostPullApproved":false,"fixtureInstalled":false}\n' "${CHICO_MAINTENANCE_IMAGES:-all}" > "$task_evidence/summary.json"
