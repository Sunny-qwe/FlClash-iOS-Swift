#!/usr/bin/env python3
"""Historical fixture byte checks only. NEVER imported by SDK/render generation."""
from pathlib import Path
import hashlib
import json

BASELINE_COMMIT = 'b3b02d5b1628bd2ab60ac8ad992fff1ca40fbde5'
REVIEW_MANIFEST_SHA256 = 'e9a66dc68d0acbd1417307817133441225dfca3e348f17fdea01907f940a7256'
MANIFEST = Path(__file__).parent/'fixture/UIEvidenceFacilityReviewB3b02d5.json'
ROOT = Path(__file__).resolve().parents[1]

def sha(data):
    return hashlib.sha256(data).hexdigest()

def load_review():
    raw = MANIFEST.read_bytes()
    assert sha(raw) == REVIEW_MANIFEST_SHA256, 'Facility review manifest changed'
    result = json.loads(raw)
    assert result['baseline_commit'] == BASELINE_COMMIT
    assert result['scope'] == 'HISTORICAL_FIXTURE_BYTES_ONLY_NOT_RENDERED'
    rows = result['files']
    assert rows and len({r['path'] for r in rows}) == len(rows)
    for row in rows:
        assert row['path'].startswith(('tools/', '.github/workflows/'))
        assert '..' not in Path(row['path']).parts
    return result

def reverse_reviewed_fixture(path, raw):
    """Reject unknown/drifted current files; restore precisely reviewed b3 bytes."""
    from ui_evidence_v2_review import normalize_current
    raw = normalize_current(path, raw)
    rows = [r for r in load_review()['files'] if r['path'] == path]
    assert len(rows) == 1, 'Unreviewed facility path: '+path
    row = rows[0]
    assert sha(raw) == row['reviewed_sha256'], 'Unreviewed current facility bytes: '+path
    result = raw
    previous_start = len(raw)+1
    assert row['reverse_spans'], 'No exact facility edit'
    for span in reversed(row['reverse_spans']):
        start, end = span['start'], span['end']
        assert 0 <= start <= end <= len(raw) and end < previous_start
        before, after = span['baseline_text'].encode(), span['reviewed_text'].encode()
        assert raw[start:end] == after, 'Exact facility span changed'
        result = result[:start]+before+result[end:]
        previous_start = start
    assert sha(result) == row['baseline_sha256'], 'Facility inverse mismatch: '+path
    return result
