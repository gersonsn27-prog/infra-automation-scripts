#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
monitor-conflito-ip.py — Detecta e PREVINE conflitos de IP na a rede.

Cruza ARP x DHCP do MikroTik da sede e age em 3 frentes:
  Tipo A — CONFLITO ATIVO: mesmo IP com MACs diferentes (ARP vs DHCP) -> ALERTA
  Tipo C — IP fixo na faixa DHCP sem reserva -> AUTO-RESERVA no DHCP (prevenção)
  Tipo B — ARP estático (pinned manual) -> relata (não mexe, exige revisão humana)

Saída: silencioso (stdout vazio) quando nada a fazer. Imprime só quando age,
para servir de mensagem direta no Telegram (cron no_agent=True).

Uso:  python3 monitor-conflito-ip.py [--dry-run]
"""

import subprocess
import re
import sys
import ipaddress

# ---------- Config ----------
import os
MT_HOST = os.environ["MT_HOST"]
MT_PORT = os.environ.get("MT_PORT", "22")
MT_USER = os.environ["MT_USER"]
MT_PASS = os.environ["MT_PASS"]      # carregue de /etc/infra-scripts/env

# sub-rede interna principal -> servidor DHCP correspondente
POOLS = {
    "192.0.2.0/24": "dhcp1",   # rede interna
    "198.51.100.0/24": "dhcp2", # gerência
}

# MACs "blackhole" propositais (não são dispositivos reais)
BLACK = {"00:00:00:00:00:00", "00:00:00:00:00:01"}

# IPs que NUNCA devem ser auto-reservados (gateway, broadcast, reservas manuais)
NEVER_RESERVE = {"192.0.2.0", "192.0.2.1", "198.51.100.1"}

DRY_RUN = "--dry-run" in sys.argv


# ---------- SSH MikroTik ----------
def mt(cmd):
    """Executa comando RouterOS via sshpass e devolve stdout."""
    r = subprocess.run(
        ["sshpass", "-p", MT_PASS, "ssh", "-p", MT_PORT,
         "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=15",
         f"{MT_USER}@{MT_HOST}", cmd],
        capture_output=True, text=True, timeout=45,
    )
    return r.stdout


# ---------- Parsers ----------
def parse_arp(txt):
    out = {}
    for b in re.split(r"\r?\n\s*\r?\n", txt):
        b = "\n".join(l for l in b.splitlines()
                      if not l.strip().startswith("Flags:"))
        b = b.strip()
        if not b:
            continue
        m = re.search(r"address=([\d\.]+)\s+mac-address=([0-9A-Fa-f:]+)", b)
        if not m:
            continue
        ip, mac = m.group(1), m.group(2).upper()
        head = b.splitlines()[0]
        fl = re.match(r"\s*\d+\s+([XIDHPC]*)\s*", head)
        flags = fl.group(1) if fl else ""
        cm = re.search(r";;;\s*(.+)", head)
        comment = cm.group(1).strip() if cm else ""
        out[ip] = dict(mac=mac, flags=flags, comment=comment,
                       static=("D" not in flags))
    return out


def parse_dhcp(txt):
    out = {}
    for b in re.split(r"\r?\n\s*\r?\n", txt):
        b = "\n".join(l for l in b.splitlines()
                      if not l.strip().startswith("Flags:"))
        b = b.strip()
        if not b:
            continue
        m = re.search(r"address=([\d\.]+)\s+mac-address=([0-9A-Fa-f:]+)", b)
        if not m:
            continue
        ip, mac = m.group(1), m.group(2).upper()
        head = b.splitlines()[0]
        fl = re.match(r"\s*\d+\s+([XDRB]*)\s*", head)
        flags = fl.group(1) if fl else ""
        cm = re.search(r";;;\s*(.+)", head)
        comment = cm.group(1).strip() if cm else ""
        mh = re.search(r"host-name=\"([^\"]*)\"", b)
        host = mh.group(1) if mh else ""
        out[ip] = dict(mac=mac, hostname=host, comment=comment,
                       dynamic=("D" in flags))
    return out


def pool_of(ip):
    """Retorna (sub-rede, servidor) se o IP cai numa faixa monitorada."""
    a = ipaddress.ip_address(ip)
    for cidr, srv in POOLS.items():
        net = ipaddress.ip_network(cidr)
        if a in net and str(a) not in NEVER_RESERVE and not str(a).endswith(".0"):
            return cidr, srv
    return None, None


# ---------- Main ----------
def main():
    arp = parse_arp(mt("/ip arp print detail"))
    dhcp = parse_dhcp(mt("/ip dhcp-server lease print detail"))

    alertas = []
    acoes = []

    # ---- Tipo A: conflito ativo (mesmo IP, MACs diferentes) ----
    for ip in sorted(set(arp) & set(dhcp), key=lambda x: ipaddress.ip_address(x)):
        am, dm = arp[ip]["mac"], dhcp[ip]["mac"]
        if am in BLACK or dm in BLACK or am == dm:
            continue
        alertas.append(
            f"🔴 CONFLITO {ip}: ARP={am} ({arp[ip]['comment'] or '?'}) "
            f"x DHCP={dm} ({dhcp[ip]['hostname'] or dhcp[ip]['comment'] or '?'})")

    # ---- Tipo C: IP fixo na faixa DHCP sem reserva -> auto-reserva ----
    for ip in sorted(arp, key=lambda x: ipaddress.ip_address(x)):
        e = arp[ip]
        if e["mac"] in BLACK or ip in dhcp:
            continue
        cidr, srv = pool_of(ip)
        if not cidr:
            continue
        # MAC já tem lease em OUTRO ip? (dispositivo já gerido) -> pula
        mac_has_lease = any(dhcp[i]["mac"] == e["mac"] for i in dhcp)
        if mac_has_lease:
            continue
        if DRY_RUN:
            acoes.append(f"🟡 [dry-run] reservaria {ip} -> {e['mac']} "
                         f"({e['comment'] or 'sem comentário'})")
            continue
        # reserva estática no DHCP (prevenção definitiva)
        cmd = (f"/ip dhcp-server lease add address={ip} "
               f"mac-address={e['mac']} server={srv} comment=AUTO-RESERVA")
        mt(cmd)
        acoes.append(f"✅ Reservado {ip} -> {e['mac']} "
                     f"({e['comment'] or 'sem comentário'})")

    # ---- Tipo B: ARP estático (relato, sem ação automática) ----
    estaticos = []
    for ip in sorted(arp, key=lambda x: ipaddress.ip_address(x)):
        e = arp[ip]
        if e["static"] and e["mac"] not in BLACK:
            estaticos.append(f"  · {ip}: {e['mac']} [{e['comment'] or 'sem nome'}]")
    if estaticos and alertas:
        alertas.append("\n⚠️ ARP estáticos (revisar se MAC ainda é válido):\n"
                       + "\n".join(estaticos))

    # ---- Saída ----
    if not alertas and not acoes:
        return  # silencioso = rede OK, sem notificação

    linhas = []
    if alertas:
        linhas.append("🚨 CONFLITO DE IP DETECTADO (Tipo A)\n" + "\n".join(alertas))
    if acoes:
        linhas.append("\n🔧 PREVENÇÃO (auto-reserva de IPs fixos)\n" + "\n".join(acoes))
    print("\n".join(linhas))


if __name__ == "__main__":
    main()
