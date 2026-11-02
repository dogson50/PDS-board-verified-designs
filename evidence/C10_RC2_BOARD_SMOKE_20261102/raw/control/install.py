import hashlib
import json
from pathlib import Path, PurePosixPath
import subprocess
import sys
import zipfile

root = Path('C:/Users/xj_desktop')
archive = root / 'c10_rc2_first_board_20261102.zip'
target = root / 'c10_rc2_first_board_20261102'
digest = hashlib.sha256(archive.read_bytes()).hexdigest()
assert digest == '605ca33bb9266697413e219d2258693172e22f91afce1c044a06f5edff55fedd'
assert not target.exists(), 'Do not overwrite existing package'
with zipfile.ZipFile(archive) as z:
    assert z.testzip() is None
    for name in z.namelist():
        parts = PurePosixPath(name).parts
        assert parts[0] == target.name and '..' not in parts and not PurePosixPath(name).is_absolute()
    z.extractall(root)
manifest = target / 'MANIFEST.json'
assert hashlib.sha256(manifest.read_bytes()).hexdigest() == '60b53c93c82e46abb84c5c64ebc60c011da5ae9cd60ed948078b2cbb3a7ab469'
done = subprocess.run([sys.executable, '-B', 'board_handoff.py', 'precheck'], cwd=target,
                      stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                      timeout=30, creationflags=subprocess.CREATE_NO_WINDOW)
print(done.stdout.decode('utf-8', 'replace'), flush=True)
assert done.returncode == 0, 'Package precheck failed; no hardware action'
print(json.dumps(dict(status='PACKAGE_INSTALLED_PRECHECK_PASS_NO_BOARD_ACTION',
                      path=str(target), zip_sha256=digest, hardware_accessed=False)), flush=True)
