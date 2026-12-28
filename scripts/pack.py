"""Run with Python 3.10+. Creates a player archive and an SHA-256 sidecar."""
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED, ZIP_STORED
import gzip,hashlib,io,json,re,sys,os
p=Path(__file__).resolve().parents[1]
meta=json.loads((p/'project.json').read_text(encoding='utf8'))
tag='v'+meta['version']
if len(sys.argv)>1 and sys.argv[1]!=tag:
    raise SystemExit('Tag must match '+tag)
name=meta['slug']+'-'+tag
dist=p/'dist'
dist.mkdir(exist_ok=True)
out=dist/(name+'.zip')
def sha(data):
    return hashlib.sha256(data).hexdigest()
def add(archive,path,data):
    item=ZipInfo(path,(2026,12,28,0,0,0))
    item.create_system=3
    item.external_attr=(0o100755 if path.endswith('.sh') else 0o100644)<<16
    archive.writestr(item,data,compress_type=ZIP_STORED if path.endswith(('.zip','.png','.opus')) else ZIP_DEFLATED,compresslevel=5)
def delta():
    buf=io.BytesIO()
    with ZipFile(buf,'w') as edits:
        for f in sorted((p/'src').glob('*.json')):
            spec=json.loads(f.read_text(encoding='utf8'))
            result=bytearray(spec['header'].encode())
            for _,key in spec['parts']:
                b=gzip.decompress((p/'src'/'edits'/(key+'.gz')).read_bytes())
                if sha(b)!=key:
                    raise ValueError('Damaged edit '+key)
                result.extend(b)
            if sha(result)!=spec['sha256']:
                raise ValueError('Manifest verification failed.')
            add(edits,f.name,result)
    return buf.getvalue()
with ZipFile(out,'w') as z:
    for item in sorted(p.iterdir()):
        if (item.name in ('LICENSE','README.md','CHANGELOG.md','project.json','RELEASE.md') or item.suffix in ('.cmd','.sh')) and item.is_file():
            add(z,item.name,item.read_bytes())
    for folder in ('assets','config','src','scripts'):
        for f in sorted((p/folder).rglob('*')):
            if not f.is_file() or '__pycache__' in f.parts or f.name=='pack.py' or f.suffix=='.pyc':
                continue
            if folder=='scripts' and f.name not in ['manage.py','start.ps1']:
                continue
            if folder=='src' and ('overlay' in f.parts or meta['id']=='mall' and f.suffix in ('.gz','.json')):
                continue
            add(z,f.relative_to(p).as_posix(),f.read_bytes())
    if meta['id']=='mall':
        add(z,'src/HighStreet.delta.zip',delta())
with ZipFile(out) as z:
    required={'README.md','project.json','LICENSE','config/settings.json','scripts/manage.py','scripts/start.ps1','Install.cmd','Install.sh','Uninstall.cmd','Uninstall.sh'}
    if z.testzip() or not required.issubset(z.namelist()) or len(z.namelist())!=len(set(z.namelist())):
        raise ValueError('Archive failed validation.')
    if json.loads(z.read('project.json'))!=meta or tag not in z.read('README.md').decode() or tag not in z.read('RELEASE.md').decode():
        raise ValueError('Version mismatch.')
    if not any(x.startswith('src/') for x in z.namelist()):
        raise ValueError('Missing mod files.')
checksum=sha(out.read_bytes())
out.with_name(out.name+'.sha256').write_bytes((checksum+'  '+out.name+'\n').encode())
print(out.name,checksum)

