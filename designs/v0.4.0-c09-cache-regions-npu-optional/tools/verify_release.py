"""Check byte identities of the complete publication without running hardware."""
from pathlib import Path
import hashlib,json
r=Path(__file__).resolve().parents[1]
manifest=json.loads((r/'SHA256SUMS.json').read_text(encoding='utf-8'))
bad=[n for n,h in manifest.items() if not (r/n).is_file() or hashlib.sha256((r/n).read_bytes()).hexdigest()!=h]
if bad:raise SystemExit('FAILED: '+repr(bad))
print('PASS',len(manifest),'release files verified')
