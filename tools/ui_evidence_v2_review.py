#!/usr/bin/env python3
"""Historical byte normalization only; real XCTest reads current sources."""
from pathlib import Path
import hashlib, json, subprocess
ROOT=Path(__file__).resolve().parents[1]
MANIFEST=Path(__file__).parent/'fixture/UIEvidenceContinuation142dc6d.json'
MANIFEST_SHA256='856a94a8aaa7c19b1cdeedb7ebecd47c32ec18947494a6f889ec05072f268c9a'
def sha(data): return hashlib.sha256(data).hexdigest()
def load_review():
    raw=MANIFEST.read_bytes()
    assert sha(raw)==MANIFEST_SHA256, 'Continuation manifest drift'
    m=json.loads(raw)
    assert m['baseline_commit']=='142dc6d2dffc84b4e89ace2d9a51fc51c57802b3'
    assert m['scope']=='HISTORICAL_FACILITY_ONLY_NOT_RENDERED'
    assert len(m['files'])==len({r['path'] for r in m['files']})
    return m
def normalize_current(path, raw):
    rows=[r for r in load_review()['files'] if r['path']==path]
    if not rows: return raw
    row=rows[0]
    assert sha(raw)==row['reviewed_sha256'], 'Unreviewed continuation bytes: '+path
    result=raw
    for e in reversed(row['reverse_spans']):
        start,end=e['start'],e['end']
        assert raw[start:end]==e['reviewed_text'].encode()
        result=result[:start]+e['baseline_text'].encode()+result[end:]
    assert sha(result)==row['baseline_sha256'], 'Continuation inverse failed: '+path
    return result
def source_paths():
    # Only checkout metadata and designated generated outputs are excluded.
    listed=subprocess.check_output(['rg','--files','--hidden','--no-ignore',
        '-g','!.git/**','-g','!.git','-g','!build/**','-g','!**/__pycache__/**', '.'],
        cwd=ROOT,text=True)
    return {str(Path(p)) for p in listed.splitlines()}
def assert_current_tree():
    m=load_review()
    expected=set(m['parent_files_sha256'])|set(m['added_paths'])
    actual=source_paths()
    assert actual==expected, 'Source tree file set drift'
    for path,digest in m['parent_files_sha256'].items():
        raw=(ROOT/path).read_bytes()
        normalized=normalize_current(path,raw)
        assert sha(normalized)==digest, 'Parent source drift: '+path
    for p,d in m['production_sha256'].items():
        assert sha((ROOT/p).read_bytes())==d, 'Production drift: '+p
    return m
