# Synthetic fixture image maintenance review

The current official PostgreSQL16 Bookworm ARM64 candidate has four CRITICAL findings. The independent PostgreSQL16 Alpine candidate retains one in the Go standard library compiled into gosu. The current Caddy Alpine candidate has one in brotli-libs. None is approved for host pull. Preserve original raw reports; no VEX, ignore list, severity override or package deletion is introduced.

This manual main-only workflow requires infra-apply-dev approval, repeats governance after waiting and uses a disposable native ARM64 runner. It has no id-token permission, AWS credential action, ECR publication, state/backend/tfvars/Secrets Manager access, database data, SSM execution or host installation. Artifacts contain package inventories, image metadata and synthetic tool versions only. A failed scan cannot claim completion.

PostgreSQL16 Alpine is considered only for the synthetic fixture. It does not approve a distribution/locale/extension choice for the real restored database. Rebuild gosu1.20 from commit29b939aa5bd4dc588af765b8248f6e39150d2565 using official Go1.27.3 ARM64 (both archives SHA pinned), preserving source/module checksums and replacing only its binary. The prebuilt gosu1.20 release still uses Go1.24.6 and is not a remediation. A prior Windows filesystem scan detected no language files; that result is not a clean scan. The new complete image scan requires gosu stdlibv1.27.3 inventory explicitly.

Caddy upgrades brotli-libs to1.2.1-r0, busybox/busybox-binsh/ssl_client to1.37.0-r32 and libcrypto3/libssl3 to3.5.10-r0 using the signed Alpine repository and verifies the installed version. [Alpine package provenance](https://pkgs.alpinelinux.org/package/v3.23/main/aarch64/brotli-libs). Sources: [gosu1.20 release](https://github.com/tianon/gosu/releases/tag/1.20), [Go downloads](https://go.dev/dl/), [Trivy0.76.1 release](https://github.com/aquasecurity/trivy/releases/tag/v0.76.1).

The Caddy candidate removes the inherited file capability from /usr/bin/caddy. An effective file capability can make exec fail when the container bounding set drops that capability, including a version-only command; see the [upstream issue](https://github.com/caddyserver/caddy-docker/issues/396) and [Linux capability rules](https://man7.org/linux/man-pages/man7/capabilities.7.html). The post-scan probe requires getcap to report no file capabilities, then runs caddy version with all capabilities dropped, no-new-privileges, a read-only root and no network. It grants no capability to make the probe pass. Binding and service-level privileges remain part of the separate host-fixture review.

Critical or unknown/incomplete inventories block. Noncritical findings remain listed for review. Benign postgres --version, gosu user drop and caddy version probes run only after known scans pass. This is ordinary package maintenance; it runs no vulnerability PoC, corpus, fuzzing or active exploit test.

The workflow records only image/stage identifiers and exit status for a failed build or probe; raw build logs remain temporary on the runner. The exact Brotli version is checked from the complete scanner package inventory rather than human-readable apk output. A partial run preserves its package evidence and cannot produce the completion summary.

Main/source changes require new proof JSON/hash for later protected operations. Publishing/promoting final images, their final digests, installing fixture, secrets/runtime configuration, persistent data and real restore each retain their own reviews and gates. Original checkouts and uncommitted work remain untouched.

The new PostgreSQL maintenance candidate keeps the pinned gosu source and Go1.27.3 compiler, updates only golang.org/x/sys to v0.44.0 through the authenticated Go checksum database, verifies the module cache and preserves go.mod/go.sum/module build evidence. The complete final-image inventory must include that exact module once; missing/old/duplicate inventory is refused. No advisory is suppressed because of platform reachability.

Pull requests run a disposable native ARM PostgreSQL-only proof with contents:read, no Environment, no AWS/OIDC/ECR/host/data access. Manual main runs retain infra-apply-dev and may select all or postgres, default all. The summary records the selection: postgres-only success makes no claim about Caddy. Both scan paths use the vendor's official GHCR DB, preserving complete inventory and all findings. Existing Caddy findings and host promotion remain unresolved. The Alpine PostgreSQL candidate remains for fixture validation only; it does not choose the real restored database distribution/collation/extensions or approve persistent installation. No image publication or real-data use is added.

## Revisão de 08/12/2026 e exceção do Caddy

Três revisões manuais na `main` (`images=all`, Trivy 0.76.1, ARM64 nativo) mostram a evolução dos achados das imagens sintéticas da fixture, sempre com 0 CRITICAL e inventário completo:

| Execução | `main` | PostgreSQL (CRIT/HIGH/MED) | Caddy (CRIT/HIGH/MED/UNKNOWN) |
|---|---|---|---|
| [48172760418](https://github.com/Chico-IA-Empresa/Chico-Infra/actions/runs/48172760418) | `178addec` | 0 / 33 / 21 | 0 / 17 / 34 / 1 |
| [48180136120](https://github.com/Chico-IA-Empresa/Chico-Infra/actions/runs/48180136120) | `fed95c96` | 0 / 0 / 1 | 0 / 9 / 18 / 1 |
| [48186378191](https://github.com/Chico-IA-Empresa/Chico-Infra/actions/runs/48186378191) | `7e174935` | 0 / 0 / 1 | 0 / 2 / 8 / 1 |

As bases passaram a PostgreSQL 16.16 (Alpine 3.25.0) e Caddy v2.11.9 (Alpine 3.24.4). O Caddy fixa `busybox`, `busybox-binsh` e `ssl_client` em 1.37.0-r32, `libcrypto3` e `libssl3` em 3.5.10-r0 e `brotli-libs` em 1.2.1-r0; não tem file capability.

### Exceção: dois HIGH compilados no binário do Caddy

| CVE | Componente | Situação |
|---|---|---|
| CVE-2026-116587 | `github.com/go-jose/go-jose/v3` v3.0.5 | Sem versão corrigida publicada para a linha v3. A linha v4 do mesmo módulo já está em 4.1.6. |
| CVE-2026-78661 | `golang.org/x/net` v0.60.0 | Corrigido em 0.62.0, mas está compilado no binário oficial do Caddy; só sai com um Caddy novo ou recompilação. |

Também seguem listados, sem exceção formal: o UNKNOWN GO-2026-5932 (`golang.org/x/crypto` v0.57.0, no Caddy), os MEDIUM do Caddy e o MEDIUM CVE-2026-97054 (`stdlib` Go 1.27.3 do gosu, corrigido no Go 1.27.4).

- **Justificativa:** as imagens são exclusivas da fixture sintética. O Caddy só entra com o perfil `tls`, num host sem dados reais, e a fixture não publica porta de aplicação. Nenhum dos dois componentes é alcançável a partir de dados de produção.
- **Controle compensatório:** imagens por digest ARM64, usuário sem privilégio, `no-new-privileges`, `cap_drop: ALL` na imagem estática, sem socket Docker, sem host networking e sem acesso livre ao IMDS (runbook de execução Dev).
- **Vencimento:** 25/01/2027, alinhado às demais exceções do Dev. Antes disso, repetir a revisão com o Caddy mais novo disponível.
- **Condição de saída:** Caddy cujo inventário traga `golang.org/x/net` 0.62.0 ou superior e `go-jose/v3` corrigido ou removido, com nova revisão manual sem HIGH. Vencida a exceção sem essa condição, a instalação da fixture fica bloqueada.
- **Escopo:** vale somente para estes dois CVEs nestas versões, na fixture sintética. Não aprova a imagem para dados reais, para a base restaurada, nem substitui os gates de publicação e instalação. Não há VEX, lista de ignorados nem alteração de severidade: o scan bruto continua registrando os achados.
- **Evidência:** artefatos das três execuções arquivados em pasta privada; os JSONs de scan listam CVEs não corrigidos e não entram no repositório público.
- **Aprovação:** exceção solicitada na sessão de 08/12/2026. A aprovação final é do Felipe, titular da conta AWS, e continua pendente; `hostPullApproved` permanece `false` até lá.

## Publicação no ECR (`publish=true`)

O dispatch manual na `main` aceita `publish`. Com `false` (padrão) nada muda: sem AWS, `imagesPublished: false`. Com `true`, depois que `review.sh` termina com os scans aprovados, o mesmo job assume `BUILD_ROLE_ARN` (`ci-build-dev`, conta 306915830875) e roda `publish.sh` **no mesmo daemon Docker**, sem reconstruir (o build não é reproduzível).

Por imagem: confere conta, role, scan do registry BASIC e repositório `chico-dev-postgres`/`chico-dev-caddy` IMMUTABLE; envia com a tag `fixture-<commit>` (se a tag já existir, só compara, nunca sobrescreve); baixa o manifest do ECR e exige manifest único cujo config digest seja o image ID escaneado (`scripts/verify-fixture-publication.py`); espera o scan básico do ECR e exige zero CRITICAL. A saída é `publish-summary.json` com repositório, tag e digest. `hostPullApproved` e `fixtureInstalled` continuam `false`: pull no host e aceite do Felipe são passos separados.

Ordem recomendada: `images=postgres` primeiro; o Caddy só depois da aprovação da exceção dos 2 HIGH. Pré-requisito: apply do Shared com os repositórios novos.

## Revisão de 11/12/2026: Caddy recompilado e zlib 1.4

O run 48880830292 reprovou o Caddy no scan do ECR: CVE-2026-4738 (zlib) é MEDIUM no Trivy e CRITICAL no scan básico do ECR, e o Trivy passou a listar 3 HIGH no binário (go-jose v3 sem correção, klauspost/compress v1.20.1 e x/net v0.60.0). Correção: `zlib=1.4-r0` e binário do Caddy 2.11.9 recompilado no `review.sh` a partir do commit `0d98caea` (tarball com SHA256 fixado), com `compress` v1.20.2 e `x/net` v0.62.0, `go mod verify` e `go.mod`/`go.sum` na evidência. O verificador exige `--require-caddy-rebuild`. O go-jose v3 continua sob a exceção até 25/01/2027. A imagem reprovada (`fixture-10234d20…`) permanece no ECR como evidência e não deve ser usada.
