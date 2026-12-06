#!/bin/bash
# Purga a coleção ace.rogue do UniFi controller 
# Mantém a detecção de rogue ATIVA — só limpa o histórico acumulado (evita re-bloat)
set -o pipefail

source /etc/infra-scripts/env || exit 1
CTRL="$UNIFI_HOST"; USER="$UNIFI_USER"; PASS="$UNIFI_PASS"

RESULT=$(sshpass -p "$PASS" ssh -o StrictHostKeyChecking=no -o ConnectTimeout=15 "$USER@$CTRL" '
mongosh --quiet --port 27117 --eval "
var r = db.getSiblingDB(\"ace\");
var antes = r.rogue.countDocuments();
r.rogue.deleteMany({});
var depois = r.rogue.countDocuments();
print(\"rogue: \" + antes + \" -> \" + depois + \" docs\");
" 2>/dev/null
' 2>&1)

RC=$?
if [ $RC -ne 0 ]; then
  echo "⚠️ Falha no purge rogue ($CTRL): $RESULT"
  exit 0
fi

echo "🧹 UniFi rogue purge ($CTRL): $RESULT"
