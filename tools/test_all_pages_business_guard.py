#!/usr/bin/env python3
"""SOURCE ONLY: exact production baseline reconstruction and negative mutations.

Does not execute Swift, UIKit, VPN, save handlers or user containers.
"""
from pathlib import Path
import argparse, hashlib
from all_pages_business_guard import load_manifest, reverse_all_page_navigation
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--source-only',action='store_true',required=True);p.parse_args()
ROOT=Path(__file__).resolve().parents[1]
manifest=load_manifest()
paths={r['path'] for r in manifest['files']} | set(manifest['unchanged_swift_sha256'])
actual={str(p.relative_to(ROOT)) for folder in ['ConcordiOS','PacketTunnel'] for p in (ROOT/folder).rglob('*.swift')}
assert paths==actual, 'Unexpected production Swift file addition/deletion'
for path in sorted(paths):
    source=(ROOT/path).read_text()
    old=reverse_all_page_navigation(path,source)
    assert old and source
    for mutation in [source+'\n// unauthorized production drift\n',source.replace('import SwiftUI','import MissingFramework',1)]:
        if mutation==source: continue
        try: reverse_all_page_navigation(path,mutation)
        except AssertionError: pass
        else: raise AssertionError('Unreviewed mutation accepted: '+path)
from rounded_chrome_business_guard import reverse_rounded_chrome
from unittest.mock import patch
for row in manifest['files']:
    source=reverse_rounded_chrome(row['path'],(ROOT/row['path']).read_text())
    # Isolate the original a102 inverse AFTER exact runtime/rounded reversal.
    with patch('rounded_chrome_business_guard.reverse_rounded_chrome',side_effect=lambda path,text:text):
        assert reverse_all_page_navigation(row['path'],source)
        for edit in row['reverse_edits']:
            assert source.count(edit['after'])==1,'Missing original navigation fragment'
            # Missing, duplicate, or altered literal fragments must never normalize.
            for changed in [source.replace(edit['after'],edit['after']+'\n// mutated chrome fragment\n',1),
                            source+edit['after']]:
                try: reverse_all_page_navigation(row['path'],changed)
                except AssertionError: pass
                else: raise AssertionError('Changed inverse fragment accepted: '+row['path'])
old_manifest=ROOT/'tools/fixture/AdvancedPageChromeBaseline7a63101.json'
assert hashlib.sha256(old_manifest.read_bytes()).hexdigest()=='9565ac447f9b3843ad501f89e0eb634f60b1559cde5eb0192acaf70a6055754e', 'Original Advanced manifest was re-recorded'
for path,expected in manifest.get('historical_test_hash_literals_sha256',{}).items():
    import re,json
    literals=sorted(re.findall(r"['\"]([0-9a-f]{64})['\"]",(ROOT/path).read_text()))
    assert hashlib.sha256(json.dumps(literals).encode()).hexdigest()==expected, 'Historical frozen SHA literal changed: '+path
print('PASS SOURCE: all',len(paths),'production Swift files reconstruct exact delivered a102337; changed files:',len(manifest['files']))
print('PASS SOURCE: unauthorized body/dependency/comment and inverse-fragment mutations rejected; old baseline manifest/hash literals unchanged')
print('LIMITATION: literal preservation only; no Swift SDK compile, saved-data execution, complete App run, gesture or black-line acceptance')
