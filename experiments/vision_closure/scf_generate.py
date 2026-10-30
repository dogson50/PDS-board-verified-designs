"""Generate SCF endpoints from actual pre-map primitive hierarchy, not DW names."""
from collections import Counter
from pathlib import Path
import re
import run as c
import implementation as imp
import scf_entry as se


def primitives(path):
    text=path.read_text(errors='replace')
    modules={m.group(1):m.group(2) for m in re.finditer(r'^module\s+(\S+)(.*?)^endmodule',text,re.M|re.S)}
    instances={}
    pattern=re.compile(r'^\s*([A-Za-z_$][\w$]*)\s*(?:/\*.*?\*/\s*)?(?:#\(.*?\)\s*)?(\\\S+|[\w$]+)\s*\(',re.M|re.S)
    for name,body in modules.items():
        body=re.sub(r'\(\*.*?\*\)','',body,flags=re.S)
        instances[name]=[(kind,inst.lstrip('\\')) for kind,inst in pattern.findall(body) if kind.startswith('GTP_') or kind in modules]
    result=[]
    def visit(module,prefix):
        for kind,name in instances[module]:
            full=prefix+name
            if kind in modules:visit(kind,full+'/')
            else:result.append((full,kind))
    visit(c.TOP,'')
    if len(result)<30000:raise RuntimeError('incomplete mapped hierarchy')
    return result


def generate():
    row=c.read(imp.OUT/'RESULT.json')
    leaf=primitives(Path(row['vm']['path']))
    if c.sha(row['vm']['path'])!=row['vm']['sha256']:raise RuntimeError('netlist changed')
    groups=[];lines=['# Actual synth primitive endpoints. Proven CDC ownership; stage2 remains timed.']
    def add(name,src,dst,bound,skew=False):
        if not src or not dst:raise RuntimeError('empty synthesized boundary '+name)
        a='[get_cells {'+' '.join(src)+'}]';b='[get_pins {'+' '.join(p+'/D' for p in dst)+'}]'
        lines.append('set_max_delay -datapath_only '+str(bound)+' -from '+a+' -to '+b)
        if skew:lines.append('set_max_skew '+str(bound)+' -from '+a+' -to '+b)
        lines.append('set_false_path -hold -from '+a+' -to '+b)
        groups.append({'boundary':name,'source_cells':src,'destination_cells':dst,'datapath_bound_ns':bound,'skew':skew})
    def regs(prefix,stem):
        return [p for p,k in leaf if p.startswith(prefix+'/') and '/' not in p[len(prefix)+1:] and k.startswith('GTP_DFF') and re.match(re.escape(stem)+r'(?:\[|_vname$|$)',p.rsplit('/',1)[1])]
    rg='u_ethernet_video_link/u_gmii_packet_cdc'
    for stem,first in [('wptr','wptr_gray_rsync1'),('rptr','rptr_gray_wsync1')]:
        add(rg+'/'+stem,regs(rg,stem+'_gray')+regs(rg,stem+'_bin'),regs(rg,first),3.6,True)
    fifos=['u_ddr_axi_cdc/u_'+ch+'/u_fifo' for ch in ['aw','w','b','ar','r']]
    native=['control_cdc/u_'+ch+'/u_fifo' for ch in ['wreq','wrsp','rreq','rrsp']]
    native+=['shared_reads/command_cdc/u_fifo','writer/packets/u_fifo','writer/acknowledgments/u_fifo']
    native+=['shared_reads/clients[%d].response_cdc/u_fifo'%i for i in [0,1,5]]
    native=['g_npu.u_npu_endpoint/'+p for p in native]
    for fifo in fifos+native:
        if not fifo.endswith('control_cdc/u_wrsp/u_fifo'):
            ram=[p for p,k in leaf if p.startswith(fifo+'/mem') and k.startswith(('GTP_DRM','GTP_RAM'))]
            add(fifo+'/payload',ram,regs(fifo,'rd_data'),8.0)
        if fifo in native:
            for direction,first in [('wr','wr_gray_rd_sync1'),('rd','rd_gray_wr_sync1')]:
                add(fifo+'/'+direction,regs(fifo,direction+'_gray')+regs(fifo,direction+'_bin'),regs(fifo,first),4.0,True)
    irq='g_npu.u_npu_endpoint/irq_boundary'
    add(irq,regs(irq,'irq_source'),regs(irq,'irq_meta'),8.0)
    path=se.FOLDER/'constraints/closure_synth_names.scf'
    if path.exists():raise RuntimeError('do not regenerate completed constraint candidate')
    path.write_text('\n'.join(lines)+'\n')
    manifest={'status':'GENERATED_NOT_QUALIFIED','netlist_sha256':c.sha(row['vm']['path']),
        'primitive_count':len(leaf),'primitive_types':dict(Counter(k for _,k in leaf)),
        'scf':str(path),'scf_sha256':c.sha(path),'groups':groups,
        'basis':'Same ownership, bounds and first-stage-only exceptions as two-tool tested cdc_boundaries/irq_boundary; expanded using pre-map names from synthesized VM.'}
    c.write(c.EVIDENCE/'SCF_SYNTH_ENDPOINTS.json',manifest)
    print('GENERATED',len(groups),'boundaries',len(lines)-1,'constraints',flush=True)


if __name__=='__main__':generate()
