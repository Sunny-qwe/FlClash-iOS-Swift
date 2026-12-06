"""Exact, separately pinned navigation-only changes over delivered a102337.

Only historical hash checks use this inverse; rendering/typechecking always
read actual production source. The old 7a manifest and its pin stay unchanged.
"""
from pathlib import Path
import hashlib, json

MANIFEST_SHA256 = 'd48abf949ae70734712d8c0b5d0a97f38f02f78d6f330cd80de4f1c4654f4767'


def load_manifest():
    path=Path(__file__).parent/'fixture/AllPageNavigationBaselineA102337.json'
    data=path.read_bytes()
    assert hashlib.sha256(data).hexdigest()==MANIFEST_SHA256, 'navigation review manifest changed'
    value=json.loads(data)
    assert value['baseline_commit']=='a102337410aad62cb7acd7b6dd9d153bfbabd524'
    return value


def reverse_all_page_navigation(path, source):
    # Only historical hash checks see the exact delivered bc37b30 source.
    # Real extraction, SDK compilation and pixels still use current Swift.
    from rounded_chrome_business_guard import reverse_rounded_chrome
    source=reverse_rounded_chrome(path, source)
    manifest=load_manifest()
    rows=[row for row in manifest['files'] if row['path']==path]
    assert len(rows)<=1, 'ambiguous reviewed navigation path'
    if not rows:
        expected=manifest['unchanged_swift_sha256'].get(path)
        assert expected is not None, 'unreviewed source path: '+path
        assert hashlib.sha256(source.encode()).hexdigest()==expected, 'unreviewed production bytes changed: '+path
        return source
    row=rows[0]
    for edit in row['reverse_edits']:
        assert source.count(edit['after'])==1, 'exact reviewed navigation fragment changed: '+path
        source=source.replace(edit['after'],edit['before'],1)
    assert hashlib.sha256(source.encode()).hexdigest()==row['baseline_sha256'], 'non-navigation business bytes changed: '+path
    return source
