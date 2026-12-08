"""Validate shipped locale files without launching a simulator."""
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
RESOURCES = ROOT / 'UmitDietCompanion/Resources/Localization'
catalog = json.loads((RESOURCES / 'Localizable.xcstrings').read_text())
assert catalog['sourceLanguage'] == 'en'
pattern = r'%(?:\d+\$)?(?:\.\d+)?(?:lld|ld|d|f|@|%)'
for key, entry in catalog['strings'].items():
    values = [entry['localizations'][lang]['stringUnit']['value'] for lang in ('en', 'tr')]
    assert sorted(re.findall(pattern, values[0])) == sorted(re.findall(pattern, values[1])), key
for entry in json.loads((RESOURCES / 'RuntimeTurkish.json').read_text()):
    count = entry['source'].count('{*}')
    indices = {int(i) for i in re.findall(r'\{(\d+)\}', entry['translation'])}
    assert indices == set(range(1, count + 1)), entry['source']
for language in ('en', 'tr'):
    info = (RESOURCES / f'{language}.lproj/InfoPlist.strings').read_text()
    assert 'NSCameraUsageDescription' in info and 'NSHealthShareUsageDescription' in info
print(f"PASS: {len(catalog['strings'])} bilingual entries, format placeholders, runtime captures and permission resources")
