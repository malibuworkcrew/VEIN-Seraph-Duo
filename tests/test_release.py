import json,runpy,unittest,re,sys
from pathlib import Path
from xml.etree import ElementTree as ET
from hashlib import sha256
root=Path(__file__).resolve().parents[1]
mgr=runpy.run_path(str(root/'scripts/manage.py'))
d=mgr['META']
class Release(unittest.TestCase):
    def test_version(self):
        v=d['version']
        self.assertRegex(v,r'^\d+\.\d+\.\d+(-[a-z]+\.\d+)?$')
        self.assertEqual(v.split('-')[0],d['payloadVersion'])
        for file in ('README.md','CHANGELOG.md','RELEASE.md'):
            self.assertIn('v'+v,(root/file).read_text(encoding='utf8'))
    def test_configuration(self):
        values=mgr['load'](root/'config/settings.json')
        self.assertEqual(mgr['checked']({}),values)
        with self.assertRaises(ValueError):
            mgr['checked']({'__typo__':True})
        for key in values:
            with self.assertRaises(ValueError):
                mgr['checked']({key:None})
            self.assertIn(key,(root/'README.md').read_text(encoding='utf8'))
    def test_integrity(self):
        for name,h in mgr['load'](root/'tests/files.json').items():
            self.assertEqual(sha256((root/name).read_bytes()).hexdigest(),h,name)
    def test_syntax(self):
        for p in (root/'src').rglob('*'):
            if p.suffix in ['.xml','.manifest','.modinfo','.xaml']:
                ET.parse(p)
            if p.suffix=='.json':
                json.loads(p.read_text(encoding='utf-8-sig'))
            if p.suffix=='.py':
                compile(p.read_bytes(),p.name,'exec')
    def test_wrappers(self):
        for name in ['Install','Uninstall']:
            for ext in ['.cmd','.sh']:
                self.assertIn(name.lower(),(root/(name+ext)).read_text().lower())
if __name__=='__main__':
    unittest.main()

