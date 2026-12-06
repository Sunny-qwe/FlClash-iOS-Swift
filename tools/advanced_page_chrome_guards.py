"""Fixed literal chrome-only reversal for historical business-integrity hashes.

Never returns a dynamic git HEAD or blesses a newly computed file hash. The
reviewed reversal manifest AND every reconstructed complete file are pinned.
Use only for historical hashes; UI wiring/runtime extraction reads real source.
"""
from pathlib import Path
import hashlib, json

MANIFEST_SHA256 = '9565ac447f9b3843ad501f89e0eb634f60b1559cde5eb0192acaf70a6055754e'


def reverse_reviewed_page_chrome(path, source):
    # Apply the separately pinned a102337 navigation-only inverse FIRST.
    # This leaves the historical 7a manifest and every old business SHA intact;
    # rendered/source-wiring assertions continue to read actual Swift files.
    from all_pages_business_guard import reverse_all_page_navigation
    source = reverse_all_page_navigation(path, source)
    manifest = Path(__file__).parent / 'fixture/AdvancedPageChromeBaseline7a63101.json'
    assert hashlib.sha256(manifest.read_bytes()).hexdigest() == MANIFEST_SHA256, 'reviewed chrome normalization changed'
    rows = [row for row in json.loads(manifest.read_text())['files'] if row['path'] == path]
    assert len(rows) == 1, path
    row = rows[0]
    for edit in row['reverse_edits']:
        assert source.count(edit['after']) == 1, 'exact reviewed UI fragment changed: ' + path
        source = source.replace(edit['after'], edit['before'], 1)
    assert hashlib.sha256(source.encode()).hexdigest() == row['baseline_sha256'], 'non-UI business bytes changed: ' + path
    return source
