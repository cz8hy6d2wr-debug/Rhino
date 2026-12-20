import os, json, zipfile, plistlib, datetime, re, pathlib
ipa = pathlib.Path('Rhino.ipa')
repo = os.environ['GITHUB_REPOSITORY']
assert repo.lower() == 'cz8hy6d2wr-debug/rhino'
with zipfile.ZipFile(ipa) as z:
    prefix = 'Payload/Rhino.app/'
    info = plistlib.loads(z.read(prefix+'Info.plist'))
    for filename in ['LICENSE','NOTICE']:
        assert z.read(prefix+filename) == pathlib.Path(filename).read_bytes()
    assert z.getinfo(prefix+info['CFBundleExecutable']).file_size > 0
version = info['CFBundleShortVersionString']
assert re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version)
assert info['CFBundleIdentifier']=='de.rhino.auralab.noop'
base = f'https://github.com/{repo}/releases/download/v{version}/'
entry = dict(version=version, date=datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d'),
             downloadURL=base+'Rhino.ipa',size=ipa.stat().st_size,minOSVersion='17.0',
             localizedDescription='Experimentelle HRV-Fensterprüfung und anpassbare Karten für breite Displays.')
app = dict(name='Rhino', bundleIdentifier=info['CFBundleIdentifier'], developerName='Rhino · Community-Fork',
           localizedDescription='Inoffizieller, nichtkommerzieller Fork von Aura 12.2.3. Die HRV-Filter sind experimentell.',
           iconURL=base+'icon.png', versions=[entry], **{k:v for k,v in entry.items() if k != "localizedDescription"})
source = dict(name='Rhino',identifier='de.rhino.auralab.source', apps=[app],news=[])
pathlib.Path('source.json').write_text(json.dumps(source,indent=2,ensure_ascii=False)+'\n')
print('v'+version)
