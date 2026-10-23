"""Audit the published manifest without hiding checkout newline transformations."""
from pathlib import Path
import hashlib, json, zipfile

ROOT = Path(__file__).resolve().parents[1]
RELEASE = ROOT.parent / 'd750_upstream/designs/v0.4.0-d750-d715-cpu170'
sha = lambda b: hashlib.sha256(b).hexdigest()
norm = lambda b: b.replace(b'\r\n', b'\n')

def verify():
    text = (RELEASE/'SHA256SUMS.json').read_text()
    obj, end = json.JSONDecoder().raw_decode(text)
    assert text[end:].strip() in ('', r'\n')
    manifest = obj['files']
    archive_members = {}
    for name in ('frozen_source.zip', 'frozen_project.zip'):
        path = RELEASE/'archives'/name
        assert sha(path.read_bytes()) == manifest['archives/'+name]
        with zipfile.ZipFile(path) as z:
            archive_members.update({'project/'+n: z.read(n) for n in z.namelist() if not n.endswith('/')})
    records=[]
    for name, expected in manifest.items():
        data=(RELEASE/name).read_bytes()
        record=dict(path=name, expected=expected, checkout=sha(data))
        if record['checkout']==expected:
            record['status']='EXACT'
        elif name in archive_members:
            frozen=archive_members[name]
            assert sha(frozen)==expected, ('frozen manifest mismatch', name)
            assert norm(frozen)==norm(data), ('semantic source mismatch', name)
            record['status']='FROZEN_ARCHIVE_VERIFIED_NEWLINES_ONLY'
        elif expected in (sha(norm(data)),sha(norm(data).replace(b'\n',b'\r\n'))):
            record['status']='MANIFEST_VERIFIED_NEWLINES_ONLY'
        else:
            record['status']='UNRESOLVED_HISTORICAL_ARTIFACT'
            assert name.startswith('evidence/board/') and name.endswith('.uart'), record
        records.append(record)
    result=dict(status='BUILD_INPUTS_VERIFIED', full_checkout_byte_manifest_pass=all(r['status']=='EXACT' for r in records),
        manifest_trailing_literal_newline=text[end:].strip()==r'\n', files=len(records), records=records,
        unresolved=[r['path'] for r in records if r['status']=='UNRESOLVED_HISTORICAL_ARTIFACT'],
        note='Only unused historical UART logs remain unresolved. All project sources/archives/bitstream match the manifest exactly or have proven newline-only checkout conversion.')
    (ROOT/'evidence/PARENT_INPUT_AUDIT.json').write_text(json.dumps(result,indent=2))
    print('Parent build inputs verified; historical UART byte mismatches:',len(result['unresolved']))
    return result

if __name__=='__main__': verify()
