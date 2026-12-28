"""Shared, dependency-free installation manager. Run from an extracted release."""
import argparse, hashlib, json, os, re, shutil, subprocess, sys, tempfile, uuid
from pathlib import Path
from zipfile import ZipFile
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / 'src'
def require(ok, message):
    if not ok:
        raise ValueError(message)

def load(path):
    def unique(pairs):
        result = {}
        for k, v in pairs:
            require(k not in result, f'Duplicate setting {k}')
            result[k] = v
        return result
    return json.loads(path.read_text(encoding='utf-8-sig'), object_pairs_hook=unique)

META = load(ROOT/'project.json')
ID = META['id']
SCHEMA = META['settings']
HOME = Path.home()/'.game-mod-settings'/ID
DEFAULT = ROOT/'config'/'settings.json'
PROFILE = HOME/'settings.json'
RECEIPT = '.mod-install.json'

def digest(data):
    return hashlib.sha256(data).hexdigest()

def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data if isinstance(data,bytes) else data.encode('utf8'))

def checked(data):
    require(type(data) is dict, 'Configuration must be a JSON object.')
    require(not (set(data)-set(SCHEMA)), 'Unknown settings: '+str(set(data)-set(SCHEMA)))
    values = {}
    for key,(default,limits,description) in SCHEMA.items():
        x = data.get(key, default)
        if type(default) == bool:
            valid = type(x) == bool
        elif type(default) == str:
            valid = type(x) == str and x in limits
        else:
            valid = type(x) in ([int] if type(default)==int else [int,float]) and limits[0] <= x <= limits[1]
        require(valid, f'Invalid value for {key}. See README.md for permitted values.')
        values[key] = x
    return values

def config(arg):
    src = Path(arg).resolve() if arg else PROFILE if PROFILE.exists() else DEFAULT
    print('Using', src)
    values=checked(load(src))
    return values

def save_config(values):
    require(not PROFILE.is_symlink(),'Settings path is a link.')
    PROFILE.parent.mkdir(parents=True,exist_ok=True)
    if PROFILE.exists() and load(PROFILE)==values:
        return
    tmp = PROFILE.with_name(uuid.uuid4().hex+'.tmp')
    write(tmp,json.dumps(values,indent=2)+'\n')
    tmp.replace(PROFILE)
    print('Settings saved at',PROFILE)

def windows_documents():
    import winreg
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER,r'Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders') as key:
        return Path(os.path.expandvars(winreg.QueryValueEx(key,'Personal')[0]))

def steam():
    paths = [Path.home()/'.steam/steam',Path.home()/'.local/share/Steam',
             Path.home()/'Library/Application Support/Steam',
             Path.home()/'.var/app/com.valvesoftware.Steam/.local/share/Steam']
    if os.name=='nt':
        import winreg
        paths.append(Path(os.environ.get('ProgramFiles(x86)',''))/'Steam')
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER,r'Software\Valve\Steam') as key:
                paths.append(Path(winreg.QueryValueEx(key,'SteamPath')[0]))
        except OSError:
            pass
        for letter in 'CDEFGHIJKLMNOPQRSTUVWXYZ':
            paths.extend([Path(letter+':/SteamLibrary'),Path(letter+':/Steam')])
    for p in paths.copy():
        vdf = p/'steamapps/libraryfolders.vdf'
        if vdf.is_file():
            paths.extend(Path(s.replace('\\\\','\\')) for s in re.findall(r'"path"\s+"([^"]+)"',vdf.read_text(errors='replace')))
    return sorted({(p/'steamapps').resolve() for p in paths if (p/'steamapps').is_dir()})

def discover():
    if META.get('profile'):
        if os.name=='nt':
            p=META['profile']
            base=windows_documents() if p[0]=='Documents' else Path(os.environ[p[0]])
            yield base/p[1]
        elif sys.platform.startswith('linux'):
            if ID=='apex':
                yield Path.home()/'.local/share/7DaysToDie'
            if ID=='sogdia':
                yield Path.home()/'.config/unity3d/MohawkGames/OldWorld'
            for lib in steam():
                user=lib/'compatdata'/META['app']/'pfx/drive_c/users/steamuser'
                base={'APPDATA':'AppData/Roaming','LOCALAPPDATA':'AppData/Local','Documents':'Documents'}[META['profile'][0]]
                yield user/base/META['profile'][1]
        else:
            yield Path.home()/'Library/Application Support'/META['mac']
        return
    for lib in steam():
        for name in META['folders']:
            yield lib/'common'/name
        acf=lib/('appmanifest_'+META['app']+'.acf')
        if acf.is_file():
            match=re.search(r'"installdir"\s+"([^"/\\]+)"',acf.read_text(errors='ignore'))
            if match:
                yield lib/'common'/match[1]
    if os.name=='nt':
        for letter in 'CDEFGHIJKLMNOPQRSTUVWXYZ':
            for folder in (Path(letter+':/Games'),Path(letter+':/GOG Games'),Path(letter+':/')):
                if folder.is_dir():
                    for name in META['folders']:
                        yield from folder.glob(name+'*')

def suitable(path):
    if META.get('profile'):
        return path.is_dir() and ((path/'Mods').is_dir() or path.name.lower() in META['profileNames'])
    return all((path/name).is_file() for name in META['markers'])

def select(path):
    if path:
        target=Path(path.strip('"')).expanduser().resolve()
    else:
        choices=sorted({p.resolve() for p in discover() if suitable(p)})
        if len(choices)==1:
            target=choices[0]
        else:
            for i,item in enumerate(choices,1):
                print(i,item)
            text=input('Enter the active folder path or its number. Enter cancels: ').strip()
            require(text,'Cancelled.')
            if text.isdecimal():
                require(1<=int(text)<=len(choices),'Unknown number.')
                target=choices[int(text)-1]
            else:
                target=Path(text.strip('"')).expanduser().resolve()
    require(suitable(target),'Wrong folder. Launch the game once and check the target described in README.md.')
    print('Selected',target)
    return target

def plain(path):
    require(not path.is_symlink() and not (path.exists() and getattr(path.stat(),'st_file_attributes',0)&1024),
            'Refusing a link or junction: '+str(path))

def inventory(folder):
    files={}
    for item in folder.rglob('*'):
        plain(item)
        if item.is_file() and item!=folder/RECEIPT:
            files[item.relative_to(folder).as_posix()]=digest(item.read_bytes())
    return files

def owned(folder):
    rec=folder/RECEIPT
    plain(rec)
    require(rec.is_file(),f'Unmanaged copy found at {folder}. Move it outside the game first. Keep a backup.')
    info=load(rec)
    require(info.get('project')==META['repo'] and info.get('files')==inventory(folder),
            'Files were added or changed. Back up your edits and move this copy outside the game first.')
    return info

def package_files(folder):
    """Map readable source files to their exact in-game PAK member names."""
    for name in sorted(folder.rglob('*.pakdir')):
        if name.is_dir():
            with ZipFile(name.with_suffix('.pak'),'x') as pak:
                for part in sorted(name.rglob('*')):
                    if part.is_file():
                        pak.write(part,part.relative_to(name).as_posix())
            shutil.rmtree(name)

def deploy(base,setting,remove,check=False):
    mods=base/META['mods']
    target=mods/META['folder']
    for p in [target,*target.parents]:
        if p==base:
            break
        plain(p)
    require(target.resolve().is_relative_to(base) and not ROOT.is_relative_to(target) and not target.is_relative_to(ROOT),'Unsafe destination.')
    old=owned(target) if target.exists() else None
    if remove and not old:
        print('Already absent.')
        return
    if not remove and mods.is_dir():
        for p in mods.iterdir():
            if p!=target and p.name.casefold() in {META['folder'].casefold(),(META['folder']+'.sdkmod').casefold()}:
                raise ValueError('Conflicting copy: '+str(p))
        for rival in mods.glob('*/'+META.get('identity','mod.manifest')):
            if not rival.is_relative_to(target) and META.get('unique') and META['unique'].lower() in rival.read_text(encoding='utf8',errors='ignore').lower():
                raise ValueError('Conflicting mod ID: '+str(rival))
    preflight(base,mods,target,remove)
    if check:
        if not remove:
            with tempfile.TemporaryDirectory() as tmp:
                prepare(base,Path(tmp),setting)
        print('Preflight passed.')
        return
    backup=base/'.mod-backups'/ID/uuid.uuid4().hex
    for p in [backup.parent,backup.parent.parent]:
        plain(p)
    require(backup.resolve().is_relative_to(base),'Invalid backup location.')
    with tempfile.TemporaryDirectory(dir=base,prefix='.mod-stage-') as tmp:
        stage=Path(tmp)/'payload'
        if not remove:
            stage.mkdir()
            prepare(base,stage,setting)
            contents=inventory(stage)
            require(contents,'Empty mod.')
            if old and contents==old['files'] and old['version']==META['version']:
                print('Already installed and verified.')
                return
            write(stage/RECEIPT,json.dumps(dict(project=META['repo'],version=META['version'],files=contents),indent=2))
            owned(stage)
            mods.mkdir(parents=True,exist_ok=True)
        if old:
            require(owned(target)==old,'Installation changed during setup.')
            backup.parent.mkdir(parents=True,exist_ok=True)
            target.rename(backup)
            print('Saved previous mod at',backup)
        try:
            if not remove:
                require(not target.exists(),'Target changed during installation.')
                stage.rename(target)
                owned(target)
        except Exception:
            if old and not target.exists():
                backup.rename(target)
            raise
    print('Removed' if remove else 'Installed and verified',target)

def preflight(base,mods,target,remove):
    pass

def prepare(base,stage,cfg):
    shutil.copytree(SRC/'mod',stage,dirs_exist_ok=True)
    customize(base,stage,cfg)
    package_files(stage)

def run():
    ap=argparse.ArgumentParser(description=META['repo'])
    ap.add_argument('action',choices=['install','uninstall','check'])
    ap.add_argument('folder',nargs='?')
    ap.add_argument('--config')
    ap.add_argument('--purge-config',action='store_true')
    a=ap.parse_args()
    require(sys.version_info>=(3,10),'Install Python 3.10 or newer.')
    require(os.name=='nt' or META['platform']!='windows' and (sys.platform!='darwin' or META['platform']=='profiles'),
            'This framework requires Windows. See README.md.')
    remove=a.action=='uninstall'
    if os.name=='nt':
        tasks=subprocess.run([str(Path(os.environ['SystemRoot'])/'System32/WindowsPowerShell/v1.0/powershell.exe'),'-NoProfile','-NonInteractive','-Command','(Get-Process).ProcessName'],capture_output=True,check=True).stdout.lower()
        require(not any(proc.lower().removesuffix('.exe').encode() in tasks.splitlines() for proc in META['process']), 'Close the game first.')
    values={} if remove else config(a.config)
    base=select(a.folder)
    deploy(base,values,remove,a.action=='check')
    if remove and a.purge_config:
        PROFILE.unlink(missing_ok=True)
        print('Removed personal settings. Backups retained.')
    if a.action=='install':
        save_config(values)


def preflight(base,mods,target,remove):
    if not remove:
        require((mods.parent/'UE4SS.dll').is_file() and mods.is_dir(),'Install VEINStable UE4SS 4.x first.')
def customize(base,stage,cfg):
    file=stage/'Scripts/seraph_config.lua'
    s=file.read_text(encoding='utf8')
    for k,v in cfg.items():
        s,n=re.subn(r'(?m)(?<!\w)'+k+r'\s*=\s*(true|false|[-0-9.]+|"[^"]*")',k+' = '+json.dumps(v),s)
        require(n>=1,'Missing setting '+k)
    write(file,s)

if __name__=='__main__':
    try:
        run()
    except (Exception, KeyboardInterrupt) as ex:
        print('Setup failed:',str(ex) or type(ex).__name__,file=sys.stderr)
        sys.exit(1)

