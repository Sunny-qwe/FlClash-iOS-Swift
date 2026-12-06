"""Exact single-row-tree inverse over the real published 0d85f6c source.

Historical hashes ONLY: SDK/render/FullApp must always read live production.
No runtime/rounded imports here: this is the outermost, acyclic inverse stage.
"""
from pathlib import Path
import hashlib
import json

BASELINE_COMMIT = '0d85f6ca648b2291ad5c6eaf2fad3c6d3a2b90c7'
BASELINE_TREE = '2158846bb170a010cc30a23e18d06501948f7880'
BASELINE_ARCHIVE_SHA256 = '8105074d807920a7e46bceb883d89a613d0a2ead134a84503a4ee21747537b20'
MANIFEST_SHA256 = '079b7d65283969306e75afa9587e22c744d27341afe3f59452c4f34d31c9d61b'
PROFILE_PATH = 'ConcordiOS/Views/ProfilesView.swift'
ALLOWED_PATHS = frozenset({PROFILE_PATH})


def sha256(source):
    return hashlib.sha256(source.encode('utf-8')).hexdigest()


def load_manifest():
    data = (Path(__file__).parent/'fixture/SingleTreeMenuBaseline0d85f6c.json').read_bytes()
    assert hashlib.sha256(data).hexdigest() == MANIFEST_SHA256, 'Single-tree manifest changed'
    manifest = json.loads(data)
    assert manifest['baseline_commit'] == BASELINE_COMMIT, 'Wrong single-tree baseline commit'
    assert manifest['baseline_tree'] == BASELINE_TREE, 'Wrong single-tree baseline tree'
    assert manifest['source_archive_sha256'] == BASELINE_ARCHIVE_SHA256, 'Wrong single-tree archive'
    rows = manifest['files']
    assert len(rows) == 1 and {r['path'] for r in rows} == ALLOWED_PATHS, 'Only ProfilesView may differ'
    unchanged = manifest['unchanged_swift_sha256']
    assert len(unchanged) == 117 and not (set(unchanged) & ALLOWED_PATHS), 'Wrong fixed Swift set'
    assert manifest['production_swift_count'] == 118, 'Wrong production Swift count'
    row = rows[0]
    assert row['declaration'] == 'struct ReferenceScreenshotMenu: View {'
    assert row['fragment'] == 'var body: some View {'
    assert len(row['reverse_edits']) == 1, 'Exactly one reviewed body fragment required'
    assert row['baseline_sha256'] != row['reviewed_sha256'], 'Single-tree repair missing'
    edit = row['reverse_edits'][0]
    assert edit['before'] and edit['after'] and edit['before'] != edit['after'], 'Invalid inverse fragment'
    return manifest


def reverse_single_tree_menu(path, source):
    manifest = load_manifest()
    if path != PROFILE_PATH:
        expected = manifest['unchanged_swift_sha256'].get(path)
        assert expected is not None, 'Unreviewed production source: '+path
        assert sha256(source) == expected, 'Fixed production bytes changed: '+path
        return source
    row = manifest['files'][0]
    edit = row['reverse_edits'][0]
    assert source.count(edit['after']) == 1, 'Exact single-tree body missing/duplicate/changed'
    assert sha256(source) == row['reviewed_sha256'], 'Unreviewed single-tree production bytes changed'
    source = source.replace(edit['after'], edit['before'], 1)
    assert sha256(source) == row['baseline_sha256'], 'Single-tree inverse is not real 0d85f6c bytes'
    return source
