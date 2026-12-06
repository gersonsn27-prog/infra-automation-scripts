#!/bin/bash
# Backup semanal (/export) de todos os MikroTiks das unidades remotas, enviado para um compartilhamento SMB.
# Configuração: /etc/infra-scripts/env (SMB_SERVER, SMB_CRED, SMB_DEST, SSH_USER, SSH_PASS) e lista em /etc/infra-scripts/mikrotiks.txt (IP:PORTA por linha).
source /etc/infra-scripts/env || exit 1

DATE=$(date +%Y%m%d-%H%M)
DEST_DIR="${SMB_DEST:-BKP-MIKROTIK}"
TMPDIR="/tmp/bkp-mikrotiks-$DATE"
mkdir -p "$TMPDIR"

mapfile -t ESCOLAS < <(grep -vE '^\s*(#|$)' /etc/infra-scripts/mikrotiks.txt)

SUCESSO=0
FALHA=0
FALHAS=""

echo "=== Backup Escolas - $DATE ==="
echo "Total: ${#ESCOLAS[@]} escolas"
echo ""

for ESCOLA in "${ESCOLAS[@]}"; do
  IP="${ESCOLA%%:*}"
  PORT="${ESCOLA##*:}"
  echo -n "[$IP]:$PORT ... "

  OUTPUT=$(sshpass -p "$SSH_PASS" ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 \
    -p "$PORT" "$SSH_USER@$IP" "/export" 2>/dev/null > "$TMPDIR/$IP.rsc")
  
  if [ -s "$TMPDIR/$IP.rsc" ]; then
    echo "✅ OK ($(wc -c < "$TMPDIR/$IP.rsc") bytes)"
    ((SUCESSO++))
  else
    echo "🔴 FALHA"
    ((FALHA++))
    FALHAS="$FALHAS $IP"
    rm -f "$TMPDIR/$IP.rsc"
  fi
done

echo ""
echo "=== Enviando para File Server ==="

# Compactar tudo em um tar
cd "$TMPDIR"
tar czf "/tmp/bkp-escolas-$DATE.tar.gz" *.rsc 2>/dev/null

# Enviar via SMB
smbclient "$SMB_SERVER" -U "$SMB_CRED" -t 120 \
  -c "cd $DEST_DIR; put /tmp/bkp-escolas-$DATE.tar.gz bkp-escolas-$DATE.tar.gz" 2>&1

SMB_RESULT=$?

# Limpeza
rm -rf "$TMPDIR" "/tmp/bkp-escolas-$DATE.tar.gz"

echo ""
echo "=== Resultado ==="
echo "Sucesso: $SUCESSO/${#ESCOLAS[@]}"
echo "Falha: $FALHA/${#ESCOLAS[@]}"
if [ -n "$FALHAS" ]; then
  echo "Falharam:$FALHAS"
fi
echo "SMB upload: $([ $SMB_RESULT -eq 0 ] && echo '✅ OK' || echo '🔴 FALHA')"
