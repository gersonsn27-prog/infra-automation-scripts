<div align="center">

# 🧰 Infra Automation Scripts

**Scripts de automação para operação de redes e servidores: backup de roteadores, detecção de conflito de IP, alertas de switches e rotinas de manutenção.**

![Bash](https://img.shields.io/badge/Bash-4EAA25?logo=gnubash&logoColor=white)
![Python](https://img.shields.io/badge/Python-3776AB?logo=python&logoColor=white)
![MikroTik](https://img.shields.io/badge/MikroTik-RouterOS-293239)
![UniFi](https://img.shields.io/badge/UniFi-0559C9?logo=ubiquiti&logoColor=white)

</div>

Coleção de scripts usados na rotina de infraestrutura de uma rede de ensino com ~260 unidades remotas. Todos rodam em **cron**,
ficam **silenciosos quando não há nada a fazer** e só enviam mensagem (Telegram) quando agem ou quando algo falha.

## 📦 Scripts

| Script | O que faz |
|---|---|
| `bkp-mikrotiks.sh` | Exporta a configuração (`/export`) de todos os MikroTiks remotos via SSH e envia a um compartilhamento SMB, com resumo de sucesso/falha. |
| `monitor-conflito-ip.py` | Cruza ARP × DHCP do roteador da sede: **alerta** conflito ativo, **reserva automaticamente** IP fixo dentro da faixa DHCP e **reporta** ARP estático. Modo `--dry-run`. |
| `switch-log-alerts.sh` | Lê o syslog dos switches e alerta só o que importa (queda de uplink, reboot, STP/loop/storm, severidade alta), ignorando ruído de portas de estação. |
| `purge-unifi-rogue.sh` | Limpa a coleção `rogue` do MongoDB da controladora UniFi (mantém a detecção ativa) para evitar inchaço do banco. |
| `backup-diario.sh` | Backup diário compactado de um diretório para SMB com rotação de 7 dias e alerta em caso de falha. |
| `notify-telegram.sh` | Envio de alertas via Telegram. |

## 🚀 Uso

```bash
sudo mkdir -p /etc/infra-scripts
sudo cp config/env.example /etc/infra-scripts/env && sudo chmod 600 /etc/infra-scripts/env
sudo cp config/mikrotiks.example.txt /etc/infra-scripts/mikrotiks.txt
# exemplos de cron
0 5 * * 0   /opt/infra-scripts/bkp-mikrotiks.sh
*/15 * * * * /opt/infra-scripts/switch-log-alerts.sh
*/10 * * * * set -a; . /etc/infra-scripts/env; set +a; /opt/infra-scripts/monitor-conflito-ip.py
```

Dependências: `sshpass` (ou chaves SSH), `smbclient`, `curl`, Python 3.

## 🔒 Boas práticas aplicadas

- Nenhuma credencial no código: tudo vem de `/etc/infra-scripts/env` (permissão 600).
- Operações destrutivas só onde faz sentido (rotação de backups, purge de histórico) e sempre com log.
- Prefira chaves SSH a senha em produção.

## 👥 Equipe

**Gerson Santos** — Analista de Infraestrutura e TI, COINF/SEMED São Luís – MA  
[github.com/gersonsn27-prog](https://github.com/gersonsn27-prog)
