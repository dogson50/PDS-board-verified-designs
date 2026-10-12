from pathlib import Path
import hashlib,json
r=Path(__file__).resolve().parents[1]
manifest=json.loads((r/'SHA256SUMS.json').read_text())
bad=[name for name,h in manifest.items() if not (r/name).is_file() or hashlib.sha256((r/name).read_bytes()).hexdigest()!=h]
if bad:raise SystemExit('FAILED: '+repr(bad))
print('PASS',len(manifest),'release files verified')
