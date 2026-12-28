from pathlib import Path
from hashlib import sha256
import json
root=Path(__file__).resolve().parents[1]
items={p.relative_to(root).as_posix():sha256(p.read_bytes()).hexdigest() for name in ['src','assets','scripts','config'] for p in sorted((root/name).rglob('*')) if p.is_file() and '__pycache__' not in p.parts}
(root/'tests/files.json').write_bytes((json.dumps(items,indent=2,sort_keys=True)+'\n').encode())
