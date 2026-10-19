"""Audit immutable Git bytes separately from the original pre-Git SHA256 manifest."""
from pathlib import Path
import argparse, collections, hashlib, json, subprocess, zipfile

HERE=Path(__file__).resolve().parents[1]
REPO=HERE.parents[1]
BASE='designs/v0.4.0-d750-d715-cpu170'
RELEASE=REPO/BASE
TREE='ca42ee54432b6a127ecfe369476fb6792be31e78'
BIT='89a49046ca96af5225f8c041b645aae85308128dd3ceadb09e49f1a0766885ed'
sha=lambda b:hashlib.sha256(b).hexdigest()

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--output',type=Path)
    args=parser.parse_args()
    tree=subprocess.check_output(['git','rev-parse','HEAD:'+BASE],cwd=REPO,text=True).strip()
    assert tree==TREE,('D750 baseline tree changed',tree)
    manifest=subprocess.check_output(['git','show','HEAD:'+BASE+'/SHA256SUMS.json'],cwd=REPO).decode()
    entries,end=json.JSONDecoder().raw_decode(manifest)
    trailer=manifest[end:]
    assert trailer in ('\\n','\n',''),repr(trailer)
    proc=subprocess.Popen(['git','cat-file','--batch'],cwd=REPO,stdin=subprocess.PIPE,stdout=subprocess.PIPE)
    checks=[]
    with zipfile.ZipFile(RELEASE/'archives/frozen_source.zip') as archive:
        for name,expected in entries['files'].items():
            proc.stdin.write(('HEAD:'+BASE+'/'+name+'\n').encode());proc.stdin.flush()
            header=proc.stdout.readline().split();data=proc.stdout.read(int(header[2]));assert proc.stdout.read(1)==b'\n'
            actual=sha(data);kind='exact'
            if actual!=expected:
                if name.startswith('project/') and name[8:] in archive.namelist():
                    original=archive.read(name[8:]);kind='archive_eol_only'
                elif name.startswith('evidence/board/') and name.endswith('.uart'):
                    p=HERE/'inputs/original_uart'/name.removeprefix('evidence/board/').replace('/','_')
                    original=p.read_bytes() if p.is_file() else data.replace(b'\n',b'\r\n')
                    kind='uart_mixed_eol_original' if p.is_file() else 'crlf_original'
                else:
                    original=data.replace(b'\n',b'\r\n');kind='crlf_original'
                assert sha(original)==expected,('unexplained SHA256 mismatch',name)
                assert original.replace(b'\r\n',b'\n')==data.replace(b'\r\n',b'\n'),('content changed',name)
            checks.append(dict(path=name,expected=expected,git_sha256=actual,classification=kind))
    proc.stdin.close();assert proc.wait()==0
    inputs=json.loads((HERE/'INPUTS_SHA256.json').read_text())
    for name,expected in inputs.items():assert sha((HERE/name).read_bytes())==expected,name
    assert sha((RELEASE/'bitstream/D750_D715_HOLD_MARGIN_100_50.sbit').read_bytes())==BIT
    summary=dict(collections.Counter(x['classification'] for x in checks))
    result=dict(git_tree=tree,files_checked=len(checks),inputs_checked=len(inputs),bitstream_sha256=BIT,
                manifest_valid_json=not trailer.strip(),manifest_trailer=repr(trailer),summary=summary,
                byte_exact_manifest_pass=all(x['classification']=='exact' for x in checks),
                content_equivalent_after_eol_normalization=True,unexplained_mismatches=0)
    if args.output:
        args.output.parent.mkdir(parents=True,exist_ok=True)
        args.output.write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))

if __name__=='__main__':main()
