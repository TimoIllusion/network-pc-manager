"""Network scanner that discovers devices on the local subnet via ARP."""

import ipaddress
import os
import socket

from scapy.all import ARP, Ether, conf, get_if_addr, srp


def get_local_subnet() -> str:
    """Auto-detect the local subnet based on the default interface."""
    ip = get_if_addr(conf.iface)
    # /24 covers virtually all home networks
    network = ipaddress.IPv4Network(f"{ip}/24", strict=False)
    return str(network)


# Override auto-detection with NETWORK_PC_MANAGER_SUBNET if set
DEFAULT_SUBNET = os.environ.get("NETWORK_PC_MANAGER_SUBNET") or get_local_subnet()


def scan_network(subnet: str = DEFAULT_SUBNET, timeout: int = 3) -> list[dict]:
    """Return a list of dicts with keys: ip, mac, name."""
    try:
        packet = Ether(dst="ff:ff:ff:ff:ff:ff") / ARP(pdst=subnet)
        result = srp(packet, timeout=timeout, inter=0.01, verbose=0)[0]
    except Exception as e:
        print(f"Network scan failed (requires root/sudo for raw ARP socket): {e}")
        return []

    devices = []
    for _sent, received in result:
        try:
            hostname = socket.gethostbyaddr(received.psrc)[0]
        except (socket.herror, socket.gaierror):
            hostname = "Unknown"
        devices.append(
            {
                "ip": received.psrc,
                "mac": received.hwsrc.upper(),
                "name": hostname,
            }
        )

    devices.sort(key=lambda d: d["name"])
    return devices


def ping_ip(ip: str, timeout: int = 2) -> bool:
    """Single-IP ARP probe; True if the host answers."""
    try:
        packet = Ether(dst="ff:ff:ff:ff:ff:ff") / ARP(pdst=ip)
        return len(srp(packet, timeout=timeout, inter=0.01, retry=2, verbose=0)[0]) > 0
    except Exception as e:
        print(f"ARP ping failed (requires root/sudo for raw ARP socket): {e}")
        return False



def probe_hosts(targets: dict[str, set[str]], timeout: float = 1) -> set[str]:
    """ARP-probe known hosts in one go; return the MACs that answered.

    ``targets`` maps IP -> expected MACs (uppercase; several known devices can
    share a last-known IP). A reply only counts if it comes from an expected MAC, so an IP now used by another device is not
    mistaken for the known one. Much faster than a full subnet sweep because
    scapy stops waiting as soon as every target has answered.
    """
    if not targets:
        return set()
    try:
        packet = Ether(dst="ff:ff:ff:ff:ff:ff") / ARP(pdst=list(targets))
        answered = srp(packet, timeout=timeout, inter=0.01, verbose=0)[0]
    except Exception as e:
        print(f"ARP probe failed (requires root/sudo for raw ARP socket): {e}")
        return set()
    online = set()
    for _sent, received in answered:
        mac = received.hwsrc.upper()
        if mac in targets.get(received.psrc, ()):
            online.add(mac)
    return online

if __name__ == "__main__":
    print(f"Scanning {DEFAULT_SUBNET} ...")
    for dev in scan_network():
        print(f"{dev['ip']:15s}  {dev['mac']:17s}  {dev['name']}")
