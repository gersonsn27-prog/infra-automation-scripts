#!/bin/bash
# Alerta de eventos criticos das switches da rede (syslog coletado em servidor de log)
# Foca em: uplinks, reboot/energia, STP/loop/storm, alertas de nivel alto.
# Saida vazia = silencio.

source /etc/infra-scripts/env || exit 1   # LOG_HOST, LOG_SSH_PASS
ARQ="/var/log/switches.log"
JANELA=20   # minutos

LINHAS=$(sshpass -p "$LOG_SSH_PASS" ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 "$LOG_HOST" \
  "tail -n 1200 $ARQ" 2>/dev/null | tr -d '\000')

[ -z "$LINHAS" ] && exit 0

LIMITE=$(date -d "-${JANELA} minutes" '+%Y-%m-%d %H:%M:%S')

# Portas de uplink/trunk por switch (nao alertar link down de estacao de trabalho)
FILTRO=$(printf '%s\n' "$LINHAS" | awk -v lim="$LIMITE" '
BEGIN {
  # Portas de uplink por switch: "IP-do-switch:porta"
  up["192.0.2.3:17"]=1; up["192.0.2.3:21"]=1;
  up["192.0.2.11:1"]=1; up["192.0.2.11:24"]=1;
}
{
  ts = $1" "$2
  if (ts < lim) next
  linha = $0
  low = tolower(linha)

  if (low ~ /failed to send|osapi_support|snmp task/) next
  if (low ~ /http session/) next

  if (low ~ /power|restart|reboot|stp|loop|storm|spanning tree/) { print linha; next }
  if (low ~ /<1[01]>|<1[0-1]>|alert|critical|emerg|error/) { print linha; next }

  if (low ~ /link (up|down)/) {
    n = split(linha, a, ":")
    porta = a[n]; gsub(/[^0-9]/, "", porta)
    chave = $3 ":" porta
    if (chave in up) print "UPLINK " linha
    next
  }
}' | sort -u)

[ -z "$FILTRO" ] && exit 0

echo "🚨 SWITCHES da rede — evento critico (ultimos ${JANELA}min)"
echo "$FILTRO" | tail -20 | sed 's/  */ /g'
