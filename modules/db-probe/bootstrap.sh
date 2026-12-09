# Consulta de leitura ao banco de Prod. Nenhum segredo é resolvido nem container
# iniciado aqui; o operador roda o comando revisado por SSM dentro da janela.
set -euo pipefail
umask 077
exec >>/var/log/chico-db-probe-bootstrap.log 2>&1
source /etc/os-release
test "$ID" = amzn && test "$VERSION_ID" = 2023

# Desliga (stop, nunca terminate) no prazo absoluto, antes de qualquer pacote.
task_expiry=$(date -u -d "$CHICO_PROBE_EXPIRES_UTC" '+%Y-%m-%d %H:%M:%S UTC')
cat > /etc/systemd/system/chico-probe-expiry.service <<'EOF'
[Unit]
Description=Stop temporary DB probe at reviewed deadline
[Service]
Type=oneshot
ExecStart=/usr/sbin/shutdown -P now
EOF
cat > /etc/systemd/system/chico-probe-expiry.timer <<EOF
[Unit]
Description=Absolute DB probe deadline
[Timer]
OnCalendar=$task_expiry
Persistent=true
AccuracySec=1min
Unit=chico-probe-expiry.service
[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now chico-probe-expiry.timer
if test "$(date -u +%s)" -ge "$(date -u -d "$CHICO_PROBE_EXPIRES_UTC" +%s)"; then
  shutdown -P now
  exit 1
fi
dnf install -y docker jq amazon-ssm-agent
systemctl enable --now docker amazon-ssm-agent
