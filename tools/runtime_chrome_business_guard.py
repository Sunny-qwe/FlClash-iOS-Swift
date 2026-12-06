"""Exact runtime-chrome inverse over the published 034cc94 production source.

Historical business-hash checks ONLY. SDK/render extraction must read live Swift,
never this inverse. The two reviewed declarations are not business allowlists:
whole reviewed-file and reconstructed-file SHA checks reject every other byte.
"""
from pathlib import Path
import hashlib
import json

BASELINE_COMMIT = '034cc944ca143fd91c08570b604fe6ce3b5e8f19'
BASELINE_ARCHIVE_SHA256 = '1f52f3a6444fd7b1b0001d723dd0a909329dcab9c91785d88b114e454f84efd5'
MANIFEST_SHA256 = '8f5e478bac982aa57cd70b7f7ca744d660ce2224513a3692112c5b887a5a72c1'
ALLOWED_PATHS = frozenset({
    'ConcordiOS/Views/DesignSystem.swift',
    'ConcordiOS/Views/ProfilesView.swift',
})


def sha256(source):
    return hashlib.sha256(source.encode('utf-8')).hexdigest()


def load_manifest():
    data = (Path(__file__).parent / 'fixture/RuntimeChromeBaseline034cc94.json').read_bytes()
    assert hashlib.sha256(data).hexdigest() == MANIFEST_SHA256, 'Runtime chrome manifest changed'
    manifest = json.loads(data)
    assert manifest['baseline_commit'] == BASELINE_COMMIT, 'Wrong runtime baseline commit'
    assert manifest['source_archive_sha256'] == BASELINE_ARCHIVE_SHA256, 'Wrong runtime archive'
    rows = manifest['files']
    assert len(rows) == 2 and {r['path'] for r in rows} == ALLOWED_PATHS, 'Runtime scope must be exactly two files'
    unchanged = manifest['unchanged_swift_sha256']
    assert len(unchanged) == 116 and not (set(unchanged) & ALLOWED_PATHS), 'Wrong unchanged Swift set'
    assert manifest['production_swift_count'] == 118, 'Wrong production source count'
    for row in rows:
        assert row['reverse_edits'], 'Missing exact runtime inverse'
        assert row['baseline_sha256'] != row['reviewed_sha256'], 'Runtime repair missing'
        for edit in row['reverse_edits']:
            assert edit['after'] and edit['before'] and edit['before'] != edit['after'], 'Empty runtime edit'
    return manifest


def reverse_runtime_chrome(path, source):
    # Historical hashes only: first restore the exact real 0d85f6c file.
    # Local import keeps this inverse chain acyclic; load_manifest is unchanged.
    from single_tree_menu_business_guard import reverse_single_tree_menu
    source = reverse_single_tree_menu(path, source)
    manifest = load_manifest()
    rows = [r for r in manifest['files'] if r['path'] == path]
    assert len(rows) <= 1, 'Ambiguous runtime source path'
    if not rows:
        expected = manifest['unchanged_swift_sha256'].get(path)
        assert expected is not None, 'Unreviewed production source ' + path
        assert sha256(source) == expected, 'Unreviewed production bytes changed: ' + path
        return source
    row = rows[0]
    # Check fragments as well as the whole file: missing/duplicate/edited UI
    # literals must never become broad source normalization opportunities.
    for edit in row['reverse_edits']:
        assert source.count(edit['after']) == 1, 'Exact reviewed runtime UI fragment changed: ' + path
    assert sha256(source) == row['reviewed_sha256'], 'Unreviewed runtime production bytes changed: ' + path
    for edit in row['reverse_edits']:
        assert source.count(edit['after']) == 1, 'Ambiguous runtime inverse: ' + path
        source = source.replace(edit['after'], edit['before'], 1)
    assert sha256(source) == row['baseline_sha256'], 'Non-UI bytes changed: ' + path
    return source
