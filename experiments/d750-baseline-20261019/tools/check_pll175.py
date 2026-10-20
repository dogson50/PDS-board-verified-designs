"""Vendor-model PLL configuration check, explicitly not a board measurement."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess

def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()

def patch_pll(text):
    for name, value in {'STATIC_RATIO0':'6.0','STATIC_RATIOF':'42.0',
                        'STATIC_DUTY0':'6','STATIC_DUTYF':'42'}.items():
        text, n = re.subn(r'(localparam\s+(?:real|integer)\s+'+name+r'\s*=\s*)[\d.]+',
                          lambda m: m[1]+value, text)
        assert n == 1, (name, n)
    return text

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--source',type=Path,required=True)
    ap.add_argument('--output',type=Path,required=True)
    a = ap.parse_args()
    dst=a.output.resolve();dst.mkdir(parents=True,exist_ok=False)
    src=a.source.resolve()
    model=Path('A:/pango/PDS_2025.2-ads/arch/vendor/pango/verilog/simulation/GTP_GPLL.v')
    ms=Path('A:/modletech64_2020.4/win64')
    (dst/'cpu175_pll.v').write_text(patch_pll(src.read_text(encoding='utf8')).replace('module cpu170_pll','module cpu175_pll'),encoding='utf8')
    tb='''`timescale 1ns/1fs
module tb_pll;
 reg refclk=0;
 always #4 refclk=~refclk;
 wire c0,c1,l0,l1;
 cpu170_pll baseline(.clkin1(refclk),.clkout0(c0),.lock(l0));
 cpu175_pll candidate(.clkin1(refclk),.clkout0(c1),.lock(l1));
 real t0,t1,p0,p1,hi;
 initial begin
   #50000;
   if(l0 !== 1'b1 || l1 !== 1'b1) $fatal(1,"PLL failed to lock");
   @(posedge c0); t0=$realtime;
   repeat(10000) @(posedge c0);
   p0=($realtime-t0)/10000.0;
   @(posedge c1); t1=$realtime;
   repeat(10000) @(posedge c1);
   p1=($realtime-t1)/10000.0;
   @(posedge c1);t1=$realtime;@(negedge c1);hi=$realtime-t1;
   $display("PLL_RESULT baseline_mhz=%.9f candidate_mhz=%.9f duty=%.9f",1000.0/p0,1000.0/p1,hi/p1);
   if(p1<5.71428 || p1>5.71430 || hi/p1<0.4999 || hi/p1>0.5001) $fatal(1,"frequency/duty mismatch");
   $display("PLL_MODEL_PASS");$finish;
 end
 initial begin #1000000;$fatal(1,"PLL timeout");end
endmodule
'''
    (dst/'tb_pll.sv').write_text(tb)
    commands=[('vlib',[ms/'vlib.exe','work']),('vlog',[ms/'vlog.exe','-sv',model,src,dst/'cpu175_pll.v',dst/'tb_pll.sv']),
              ('vsim',[ms/'vsim.exe','-batch','-voptargs=+acc','-modelsimini',ms.parent/'modelsim.ini','-wlf','nul','work.tb_pll','-do','run -all; quit -f'])]
    for tag,cmd in commands:
        proc=subprocess.run(list(map(str,cmd)),cwd=dst,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=180)
        (dst/(tag+'.log')).write_bytes(proc.stdout)
        assert proc.returncode==0,(tag,proc.stdout[-3000:])
    log=(dst/'vsim.log').read_text(errors='replace')
    assert 'PLL_MODEL_PASS' in log and '** Error' not in log and '** Fatal' not in log,log[-4000:]
    match=re.search(r'PLL_RESULT baseline_mhz=([\d.]+) candidate_mhz=([\d.]+) duty=([\d.]+)',log)
    result=dict(passed=True,baseline_model_mhz=float(match[1]),candidate_model_mhz=float(match[2]),duty=float(match[3]),
                reference_mhz=125,ratio_i=5,ratio_m=1,ratio_f=42,ratio_0=6,vco_mhz=1050,pfd_mhz=25,
                scope='PDS 2025.2 vendor behavioral model only; not physical PLL or FPGA measurement',
                inputs={str(p):sha(p) for p in [src,model,dst/'cpu175_pll.v',dst/'tb_pll.sv']})
    (dst/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))

if __name__=='__main__':main()
