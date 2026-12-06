#!/bin/bash
# Backup diario do agente -> compartilhamento SMB (BKP-AGENTE), retem 7 dias
set -u
source /etc/infra-scripts/env || exit 1
D=$(date +%Y%m%d); F=/tmp/agente-diario-$D.tar.gz
LOG=/var/log/bkp-agente-diario.log
alert(){ echo "$(date) ERRO: $1" >> $LOG; /opt/infra-scripts/notify-telegram.sh "🔴 Backup diario agente falhou: $1" 2>/dev/null; exit 1; }
tar czf $F -C /opt --exclude='*/cache' --exclude='*/logs' --exclude='*/venvs' --exclude='__pycache__' --exclude='*.sock' agente 2>>$LOG; [ $? -le 1 ] || alert "tar"
smbclient "$SMB_SERVER" -U "$SMB_CRED" -c "put $F BKP-AGENTE/agente-diario-$D.tar.gz" >>$LOG 2>&1 || alert "upload SMB"
# rotacao: manter 7 diarios
OLD=$(smbclient "$SMB_SERVER" -U "$SMB_CRED" -c "ls BKP-AGENTE/agente-diario-*" 2>/dev/null | awk '/agente-diario-/{print $1}' | sort | head -n -7)
for f in $OLD; do smbclient "$SMB_SERVER" -U "$SMB_CRED" -c "del BKP-AGENTE/$f" >>$LOG 2>&1; done
SZ=$(du -h $F | cut -f1); rm -f $F
echo "$(date) OK $D $SZ" >> $LOG
