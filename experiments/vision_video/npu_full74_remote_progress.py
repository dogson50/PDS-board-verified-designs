"""Read files only while the separately authorized board session is running."""
import json
from pathlib import Path

root = Path('C:/Users/xj_desktop/c10_npu_full74_20261102_r1/board_result')
rows = [dict(name=p.name, bytes=p.stat().st_size)
        for p in sorted(root.iterdir()) if p.is_file()] if root.exists() else []
result = root / 'RESULT.json'
print(json.dumps(dict(files=rows, terminal=json.loads(result.read_text('utf-8-sig'))
                      if result.exists() else None), indent=2))
