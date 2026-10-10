"""Read-only startup guard for this bare-UDP FPGA (it has no ARP responder).

Socket-send success must not be used as proof that unresolved unicast left the
NIC. Reboots erase the ActiveStore neighbor. Never change routes, firewall or
adapter policy here, or silently fall back to another transport.
"""
import json
import subprocess

BOARD_IP = '169.254.82.2'
HOST_IP = '169.254.82.148'
BOARD_MAC = '02-00-00-00-56-40'
HOST_MAC = 'B0-25-AA-9B-FC-6A'


def validate_snapshot(s):
    adapter = s.get('adapter') or {}
    neighbor = s.get('neighbor') or {}
    errors = []
    if (adapter.get('InterfaceIndex') != 2 or adapter.get('MacAddress') != HOST_MAC
            or adapter.get('Status') != 'Up' or adapter.get('LinkSpeed') != '1 Gbps'):
        errors.append('board NIC identity/link must be if2/B0-25-AA-9B-FC-6A/Up/1Gbps')
    if HOST_IP not in s.get('addresses', []):
        errors.append('board NIC local IPv4 address is missing')
    if (neighbor.get('IPAddress') != BOARD_IP or neighbor.get('InterfaceIndex') != 2
            or neighbor.get('LinkLayerAddress') != BOARD_MAC or neighbor.get('State') != 'Permanent'):
        errors.append('fixed board neighbor missing/not Permanent: no unicast video traffic may start')
    return errors


def board_link_snapshot():
    script = """$ErrorActionPreference='Stop'
$a=Get-NetAdapter -InterfaceIndex 2
$n=Get-NetNeighbor -InterfaceIndex 2 -IPAddress '169.254.82.2' -AddressFamily IPv4 -ErrorAction SilentlyContinue
@{adapter=@{InterfaceIndex=[int]$a.ifIndex;MacAddress=[string]$a.MacAddress;
Status=[string]$a.Status;LinkSpeed=[string]$a.LinkSpeed};
addresses=@(Get-NetIPAddress -InterfaceIndex 2 -AddressFamily IPv4 | ForEach-Object {$_.IPAddress});
neighbor=if($n){@{IPAddress=$n.IPAddress;InterfaceIndex=[int]$n.InterfaceIndex;
LinkLayerAddress=$n.LinkLayerAddress;State=[string]$n.State}}else{$null};
last_boot=(Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToString('o')}
| ConvertTo-Json -Depth 4 -Compress
"""
    # Keep the pipeline on the same PowerShell statement as the closing brace.
    script = script.replace("}\n| ConvertTo-Json", "} | ConvertTo-Json")
    proc = subprocess.run(['powershell.exe', '-NoProfile', '-Command', script],
        capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW, timeout=30)
    if proc.returncode:
        raise RuntimeError('board-link preflight unreadable: '+proc.stderr.decode('utf-8', 'replace'))
    snapshot = json.loads(proc.stdout.decode('utf-8-sig'))
    snapshot['policy_modified'] = False
    snapshot['errors'] = validate_snapshot(snapshot)
    return snapshot


def require_board_link():
    snapshot = board_link_snapshot()
    if snapshot['errors']:
        raise RuntimeError('; '.join(snapshot['errors'])+
            '\nIn an ADMIN PowerShell restore ONLY the board neighbor:\n'
            'New-NetNeighbor -InterfaceIndex 2 -IPAddress 169.254.82.2 '
            '-LinkLayerAddress 02-00-00-00-56-40 -State Permanent -PolicyStore ActiveStore\n'
            'If that exact entry already exists, remove it with Remove-NetNeighbor '
            '-InterfaceIndex 2 -IPAddress 169.254.82.2 -Confirm:$false first. '
            'No route/firewall/adapter changes are needed.')
    return snapshot
