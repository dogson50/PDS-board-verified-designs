"""Fail-closed checks for shared pre-board software gates."""
import argparse
from pathlib import Path
import re

def check(kind, path):
    raw=Path(path).read_bytes()
    log=raw.decode('utf-16' if raw.startswith(b'\xff\xfe') else 'utf-8-sig')
    assert not re.search(r'TEST FAILED|MODELSIM_TEST_FAIL|CONTROLLED_FAIL|MICRO_SPEECH_FAIL|PORT_TYPE_ERROR|ERROR! (list|matrix|state) crc',log)
    if kind=='isa':
        assert 'REGRESSION_SUMMARY TOTAL=71 PASS=65 FAIL=0 UNSUPPORTED=2 NOT_TESTED=4' in log
    elif kind.startswith('coremark'):
        for expected in ['seedcrc          : 0x18f2','[0]crclist       : 0xe3c1','[0]crcmatrix     : 0x0747','[0]crcstate      : 0x8d84']:
            assert expected in log,expected
        if kind=='coremark-long':
            match=re.search(r'COREMARK_METRICS cycles=(\d+) retired=(\d+) cpi_x1000=(\d+)',log)
            assert match
            c,r,ratio=map(int,match.groups())
            assert c>4294967 and r>0 and ratio==c*1000//r,(c,r,ratio)
        else:
            c,r=(375330,315440) if kind=='coremark-free' else (375356,315450)
            assert 'COREMARK_METRICS cycles=%d retired=%d cpi_x1000=1189'%(c,r) in log
        assert 'Must execute for at least 10 secs for a valid result!' in log
    elif kind=='micro-speech':
        assert 'MICRO_SPEECH_INFERENCE_PASS fixtures=3' in log
        assert len(re.findall(r'MICRO_SPEECH_METRICS fixture=\d cycles=[1-9]',log))==3
    elif kind in ('graph','graph-long'):
        assert 'AI_OPERATOR_GRAPH_PASS' in log and 'checksum=133' in log
        if kind=='graph-long':
            m=re.search(r'AI_OPERATOR_GRAPH_METRICS .*cycles=(\d+) retired=(\d+) cpi_x1000=(\d+)',log)
            assert m
            c,r,ratio=map(int,m.groups())
            assert c>4294967 and r>0 and ratio==c*1000//r,(c,r,ratio)
    elif kind=='dot4-off':
        assert 'DOT4_CONTRACT_PASS' in log
    else:
        expected={'dot_i8':'4656','gemm_i8':'49','conv_i8':'4294967293','relu_i8':'158'}[kind]
        assert 'AI_PASS' in log and 'checksum='+expected in log
    print('PREBOARD_SOFTWARE_PASS',kind)

if __name__=='__main__':
    parser=argparse.ArgumentParser(__doc__)
    parser.add_argument('kind')
    parser.add_argument('log')
    args=parser.parse_args()
    check(args.kind,args.log)
