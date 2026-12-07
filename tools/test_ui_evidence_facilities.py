#!/usr/bin/env python3
"""Exact fixture-only review and mutation rejection; NOT a native UI pass."""
from pathlib import Path
import argparse, hashlib, json, re, subprocess, sys, tempfile, zipfile
from unittest.mock import patch
import ui_evidence_fixture_review as facility
import ui_evidence_v2_review as continuation
ROOT=Path(__file__).resolve().parents[1]
sha=lambda b:hashlib.sha256(b).hexdigest()
def literals(raw):
    values=sorted(re.findall(rb'(?<![0-9a-f])[0-9a-f]{64}(?![0-9a-f])',raw))
    return sha(json.dumps(values,default=lambda v:v.decode()).encode())
def rejected(call):
    try:call()
    except AssertionError:return 1
    raise AssertionError('Unauthorized fixture bytes accepted')
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--source-only',required=True,action='store_true')
    p.add_argument('--baseline-archive',type=Path)
    a=p.parse_args();m=facility.load_review();negatives=0;inverse={}
    for row in m['files']:
        n=row['path'];raw=(ROOT/n).read_bytes()
        inverse[n]=facility.reverse_reviewed_fixture(n,raw)
        assert sha(inverse[n])==row['baseline_sha256']
        for bad in [raw+b'\n// unauthorized fixture drift\n',raw[:-1],b'X'+raw,
                    inverse[n],raw+row['reverse_spans'][0]['reviewed_text'].encode()]:
            if bad==raw:bad=raw+b'X'
            negatives+=rejected(lambda bad=bad,n=n:facility.reverse_reviewed_fixture(n,bad))
    negatives+=rejected(lambda:facility.reverse_reviewed_fixture('ConcordiOS/Views/ProfilesView.swift',b''))
    negatives+=rejected(lambda:facility.reverse_reviewed_fixture('tools/fixture/Unreviewed.swift',b''))
    with tempfile.TemporaryDirectory(prefix='ui-facility-manifest-negative-') as d:
        target=Path(d)/'tampered.json';target.write_bytes(facility.MANIFEST.read_bytes()+b'\n')
        with patch.object(facility,'MANIFEST',target):negatives+=rejected(facility.load_review)
    for n,d in m['production_sha256'].items():assert sha((ROOT/n).read_bytes())==d,'Production changed: '+n
    roots=['ConcordiOS','PacketTunnel','ConcordiOS.xcodeproj','rust','patches']
    listed=subprocess.check_output(['rg','--files','--hidden','--no-ignore',*[str(ROOT/d) for d in roots]],text=True)
    actual={str(Path(p).relative_to(ROOT)) for p in listed.splitlines()}
    actual.add('tools/build-tsnet-ios.sh')
    assert actual==set(m['production_sha256']),'Complete production path set drift'
    for n,d in m['unchanged_fixture_sha256'].items():assert sha(continuation.normalize_current(n,(ROOT/n).read_bytes()))==d,'Old contract/fixture changed: '+n
    for n,d in m['historical_python_hash_literals_sha256'].items():assert literals(continuation.normalize_current(n,(ROOT/n).read_bytes()))==d,'Historical SHA literal drift: '+n
    for n in ['tools/test_ui_repair_render.py','tools/test_full_app_navigation.py','tools/test_navigation_chrome_render.py']:
        raw=(ROOT/n).read_text()
        assert 'ui_evidence_fixture_review' not in raw and 'reverse_reviewed_fixture' not in raw,'Inverse leaked into real rendering'
    archive=a.baseline_archive
    if archive is None:
        local=ROOT.parent/'single-tree-menu-source-b3b02d5.zip'
        if local.exists():archive=local
    if archive is not None:
        assert sha(archive.read_bytes())==m['baseline_archive_sha256']
        with zipfile.ZipFile(archive) as z:
            assert z.testzip() is None and z.comment.decode().strip()==m['baseline_commit']
            old={n.split('/',1)[1]:z.read(n) for n in z.namelist() if not n.endswith('/')}
        for n,b in inverse.items():assert b==old[n],'Real b3b02d5 fixture inverse BYTE mismatch: '+n
        for n in m['production_sha256']:assert (ROOT/n).read_bytes()==old[n],'Real production BYTE mismatch: '+n
        print('PASS SOURCE: exact real b3b02d5 ZIP inverse and complete production bytes; no production changes')
    else:print('ARCHIVE_COMPARISON_NOT_RUN: exact pinned SHA checks only; not a runtime pass')
    for name in ['UIEvidenceContinuationContractTests.py','OverlayAXStabilityContractTests.py','FullAppSheetScopeContractTests.py','NavigationShadowDiagnosticsContractTests.py']:
        subprocess.run([sys.executable,str(ROOT/'tools/fixture'/name)],check=True)
    print('PASS SOURCE:',len(inverse),'exact reviewed fixture/runner files;',negatives,'drift/old/missing/duplicate/unknown/manifest negatives rejected')
    print('SOURCE_ONLY_NOT_RENDERED: no SDK/XCTest, 41 screenshots, pixels, gesture or full-App acceptance')
if __name__=='__main__':main()
