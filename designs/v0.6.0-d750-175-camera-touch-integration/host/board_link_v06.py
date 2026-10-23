"""Read-only board NIC guard; interface identity follows the selected host."""
import ipaddress
import json
import subprocess


def require_board_link(bind_ip: str, target_ip: str, interface_mac: str) -> dict:
    bind_ip = str(ipaddress.IPv4Address(bind_ip))
    target_ip = str(ipaddress.IPv4Address(target_ip))
    script = r"""$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$ip=@(Get-NetIPAddress -AddressFamily IPv4 -IPAddress 'BIND_IP')
if($ip.Count -ne 1){throw 'Expected exactly one adapter with the selected bind IP'}
$a=Get-NetAdapter -InterfaceIndex $ip[0].InterfaceIndex
$n=Get-NetNeighbor -InterfaceIndex $a.ifIndex -IPAddress 'TARGET_IP' -AddressFamily IPv4 -ErrorAction SilentlyContinue
@{adapter=@{index=[int]$a.ifIndex;mac=[string]$a.MacAddress;status=[string]$a.Status;speed=[string]$a.LinkSpeed};
ip=[string]$ip[0].IPAddress;prefix=[int]$ip[0].PrefixLength;
neighbor=if($n){@{ip=[string]$n.IPAddress;mac=[string]$n.LinkLayerAddress;state=[string]$n.State}}else{$null}}
| ConvertTo-Json -Depth 4 -Compress
""".replace("BIND_IP", bind_ip).replace("TARGET_IP", target_ip).replace("}\n|", "} |")
    result = subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", script],
                            capture_output=True, timeout=30, creationflags=subprocess.CREATE_NO_WINDOW)
    if result.returncode:
        raise RuntimeError("Cannot inspect selected board NIC: " + result.stderr.decode("utf-8", "replace"))
    snapshot = json.loads(result.stdout.decode("utf-8-sig"))
    adapter = snapshot["adapter"]
    neighbor = snapshot.get("neighbor") or {}
    if (adapter["mac"].upper() != interface_mac.upper() or adapter["status"] != "Up"
            or adapter["speed"] != "1 Gbps"):
        raise RuntimeError("Selected board NIC identity/link mismatch: " + json.dumps(snapshot))
    network = ipaddress.IPv4Interface(f"{bind_ip}/{snapshot['prefix']}").network
    if ipaddress.IPv4Address(target_ip) not in network:
        raise RuntimeError("Board IP is not directly reachable on selected NIC subnet")
    if (neighbor.get("ip") != target_ip or neighbor.get("mac", "").upper() != "02-00-00-00-56-40"
            or neighbor.get("state") != "Permanent"):
        raise RuntimeError(f"Board static neighbor missing on if{adapter['index']}; "
                           "restore only the board IP/MAC entry with administrative privileges")
    snapshot["policy_modified"] = False
    return snapshot
