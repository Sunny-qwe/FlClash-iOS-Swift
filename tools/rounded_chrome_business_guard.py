"""Pin the four explicit rounded-chrome/menu edits over delivered bc37b30.

Used ONLY by historical hash checks. Native source extraction and SDK builds
always read actual production files, never this reconstructed source.
"""
from pathlib import Path
import hashlib, json

MANIFEST_SHA256 = '6007f900d52de8b05fe7a84099652f8e2bb5ae62e6907a0bc5b500d649a28af1'


def load_manifest():
    data=(Path(__file__).parent/'fixture/RoundedChromeBaselineBc37b30.json').read_bytes()
    assert hashlib.sha256(data).hexdigest()==MANIFEST_SHA256,'Rounded UI manifest changed'
    value=json.loads(data)
    assert value['baseline_commit']=='bc37b30772ff2488e00228f12902f61abf280f0e'
    return value


def reverse_rounded_chrome(path,source):
    # Only historical hashes see the exact published 034cc94 source.
    # Native extraction/rendering still reads current production Swift directly.
    from runtime_chrome_business_guard import reverse_runtime_chrome
    source=reverse_runtime_chrome(path,source)
    manifest=load_manifest()
    rows=[r for r in manifest['files'] if r['path']==path]
    assert len(rows)<=1,'Ambiguous rounded chrome source'
    if not rows:
        expected=manifest['unchanged_swift_sha256'].get(path)
        assert expected is not None,'Unreviewed production source '+path
        assert hashlib.sha256(source.encode()).hexdigest()==expected,'Unreviewed production bytes changed: '+path
        return source
    row=rows[0]
    for edit in row['reverse_edits']:
        assert source.count(edit['after'])==1,'Exact reviewed rounded UI fragment changed: '+path
        source=source.replace(edit['after'],edit['before'],1)
    assert hashlib.sha256(source.encode()).hexdigest()==row['baseline_sha256'],'Non-UI bytes changed: '+path
    return source
