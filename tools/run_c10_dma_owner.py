"""One isolated transaction-owner DMA mux experiment; never launch SoC or P&R implicitly."""
import argparse
from collections import Counter, defaultdict
import difflib
import json
from pathlib import Path
import re
import shutil
import subprocess
import time

from analyze_c10_interconnect import cells, modules, output_cone, stats
from analyze_c10_operand_placement import sites
from modelsim_result_gate import result_gate
from run_c10_boot_placement import PDS, REPO, TOP, sha, write

LAB = Path('A:/PDS-D750-p125-c10-integration-20261028')
ROOT = LAB / 'experiments/shared_dma_owner_r1'
BASE = LAB / 'experiments/capture_fanout_r1/soc_synth_initialized'
DDR = LAB / 'input/project/imports/b044/ddr'
PROJECT = REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/project'
EVIDENCE = REPO / 'evidence/C10_DMA_OWNER_20261029'
BIN = Path('A:/modletech64_2020.4/win64')
DEPS = ['uiFDMA.v', 'WFIFOdma_v1.v', 'RFIFOdma_v1.v', 'sfifo.v',
        'dma_stream_packer.v', 'uisetvbuf.v', 'WFIFO_VIDEO.v', 'RFIFO_VIDEO.v']


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError('source anchor not unique: ' + old[:90])
    return text.replace(old, new, 1)


def prepare():
    ROOT.mkdir(exist_ok=False)
    EVIDENCE.mkdir(exist_ok=False)
    original = (DDR / 'DMA4DDR_ctrl_v1.v').read_text(encoding='utf-8')
    source = replace_once(original, 'reg [3:0]ddr_write_mode;',
                          'reg [3:0]ddr_write_mode;\nreg [4:0] write_owner_oh;')
    start = source.index('reg [AXI_DATA_WIDTH-1:0] O_fdma_wdata_r;')
    end = source.index('assign O_fdma_wstrb=O_fdma_wstrb_r;', start) + len('assign O_fdma_wstrb=O_fdma_wstrb_r;')
    source = source[:start] + '''// Owner is captured only on a write grant and held through all responses.
assign O_fdma_wdata = ({AXI_DATA_WIDTH{write_owner_oh[0]}} & O_fdma_w0data) |
                     ({AXI_DATA_WIDTH{write_owner_oh[1]}} & O_fdma_w1data) |
                     ({AXI_DATA_WIDTH{write_owner_oh[2]}} & O_fdma_w2data) |
                     ({AXI_DATA_WIDTH{write_owner_oh[3]}} & O_fdma_w3data) |
                     ({AXI_DATA_WIDTH{write_owner_oh[4]}} & I_NW_data);
assign O_fdma_wstrb = ({AXI_DATA_WIDTH/8{write_owner_oh[0]}} & O_fdma_w0strb) |
                     ({AXI_DATA_WIDTH/8{write_owner_oh[1]}} & O_fdma_w1strb) |
                     ({AXI_DATA_WIDTH/8{write_owner_oh[2]}} & O_fdma_w2strb) |
                     {AXI_DATA_WIDTH/8{write_owner_oh[3]}} |
                     ({AXI_DATA_WIDTH/8{write_owner_oh[4]}} & I_NW_strb);''' + source[end:]
    source = replace_once(source, 'ddr_write_mode<=core2ddr_mode;\n              ddr_read_mode',
                          "ddr_write_mode<=core2ddr_mode;\n              write_owner_oh<=5'b00010;\n              ddr_read_mode")
    source = replace_once(source, 'npu_read_owner <= arb_grant_oh[10];',
                          '''npu_read_owner <= arb_grant_oh[10];
        if (arb_grant_oh[0] || arb_grant_oh[3] || arb_grant_oh[4] ||
            arb_grant_oh[5] || arb_grant_oh[9])
          write_owner_oh <= {arb_grant_oh[9], arb_grant_oh[5], arb_grant_oh[4],
                             arb_grant_oh[3], arb_grant_oh[0]};''')
    (ROOT / 'DMA4DDR_ctrl_v1.v').write_text(source, encoding='utf-8')
    (ROOT / 'baseline.v').write_text(original, encoding='utf-8')
    patch = ''.join(difflib.unified_diff(original.splitlines(True), source.splitlines(True),
                                        fromfile='baseline/DMA4DDR_ctrl_v1.v', tofile='candidate/DMA4DDR_ctrl_v1.v'))
    (EVIDENCE / 'candidate.patch').write_text(patch, encoding='utf-8')
    record = {'hypothesis': 'Latch one-hot write owner at existing arbitration boundary to remove encoded decode from 256bit/32bit mux. No data stage, new memory, traffic or cycles.',
              'scope': 'ISOLATED_CANDIDATE_FORMAL_RTL_UNCHANGED',
              'baseline': str(DDR / 'DMA4DDR_ctrl_v1.v'), 'baseline_sha256': sha(ROOT / 'baseline.v'),
              'candidate': str(ROOT / 'DMA4DDR_ctrl_v1.v'), 'candidate_sha256': sha(ROOT / 'DMA4DDR_ctrl_v1.v'),
              'estimated_cost': {'owner_ff': 5, 'added_ddr_bytes': 0, 'added_cycles': 0, 'added_drm': 0},
              'stop_rule': 'Reject protocol mismatch or increased RAM/APM, LUT growth without lower mapped cone cost/depth/fanout. Module synth <=10min each. Full74/SoC/Place require explicit prior result review. No Route.',
              'protected_process': 63304, 'git_head': subprocess.check_output(['git','rev-parse','HEAD'],cwd=REPO,text=True).strip()}
    write(EVIDENCE / 'CANDIDATE.json', record)


def bindings(text, instance):
    found = re.search(r'\b(\w+)\s+' + re.escape(instance) + r'\s*\((.*?)\);', text, re.S)
    if not found:
        raise RuntimeError('missing hierarchy instance ' + instance)
    return found[1], {canonical(k):v.strip() for k,v in
                      re.findall(r'\.((?:\\\S+\s+)|\w+)\s*\(([^()]*)\)', found[2])}


def canonical(net):
    return re.sub(r'\s+', '', net).replace('\\','')


def export_bridge():
    out=ROOT/'readonly_bridge'
    out.mkdir(exist_ok=False)
    protected=[BASE/'capacity_soc.pds',BASE/('prj_tasks/pnr_1/place_route/'+TOP+'_plc.adf'),
               BASE/('prj_tasks/syn_1/synthesize/'+TOP+'_syn.vm')]
    before={str(p):sha(p) for p in protected}
    script=out/'export.tcl'
    script.write_text('''open_project {%s}
set_option max_threads 8
open_design -action place
generate_constraint -file {%s} -logic -detail -module_inst u_ddr_axi_cdc
puts "DMA_READONLY_BRIDGE_EXPORT_NO_FLOW_NO_SAVE"
exit
'''%((BASE/'capacity_soc.pds').as_posix(),(out/'bridge.pcf').as_posix()))
    step=run([PDS,'-file',script],out,'export',180)
    unchanged=all(sha(Path(p))==value for p,value in before.items())
    record={'scope':'READONLY_PLACED_LOGIC_EXPORT_NOT_NEW_PLACE','step':step,'protected_sha256':before,
            'protected_unchanged':unchanged,'export_sha256':sha(out/'bridge.pcf') if (out/'bridge.pcf').exists() else None}
    record['status']='PASS_READONLY_EXPORT' if step['exit_code']==0 and unchanged and record['export_sha256'] else 'FAIL'
    write(EVIDENCE/'BRIDGE_EXPORT.json',record)
    print(json.dumps(record,indent=2),flush=True)


def output_bits(primitive, outpins):
    return {canonical(net):c for c in primitive for pin,value in c['pins'].items()
            if pin in outpins for net in value.strip('{}').split(',')}


def connectivity():
    vm = BASE / ('prj_tasks/syn_1/synthesize/' + TOP + '_syn.vm')
    names = ['DMA4DDR_ctrl_v1', 'uiFDMA', 'p125_mirror_writeback', TOP]
    selected = modules(vm, names)
    logic, macros = sites(LAB / 'experiments/capture_fanout_r1/read_only_physical_exports')
    if (ROOT/'readonly_bridge/bridge.pcf').exists():
        more,_=sites(ROOT/'readonly_bridge')
        logic.update(more)
    logic={k:sorted(v) for k,v in logic.items()}
    alias_sites=defaultdict(set)
    for name,points in logic.items():
        alias_sites[name].update(points)
        parent,_,leaf=name.rpartition('/')
        if leaf.startswith(('gateop','opit_','ram32','RAM32')):
            alias_sites[parent].update(points)
    def locations(name):
        return sorted(alias_sites.get(name,()))
    dma = selected['DMA4DDR_ctrl_v1']
    primitive = cells(dma)
    outpins = {'Q', 'Z', 'Z5', 'Z6', 'P', 'DOA', 'DOB', 'COUT'}
    drivers = output_bits(primitive,outpins)
    loads = defaultdict(list)
    for c in primitive:
        for pin,net in c['pins'].items():
            if pin not in outpins:
                loads[canonical(net)].append((c,pin))
    groups = {}
    edges = []
    for bus in ['O_fdma_w0data','O_fdma_w1data','O_fdma_w2data','O_fdma_w3data','I_NW_data','I_NW_strb']:
        found = []
        for bit in range(32 if bus.endswith('strb') else 256):
            mapped_bus={'I_NW_data':'g_npu.u_npu_endpoint/engine/write_data[1]',
                        'I_NW_strb':'g_npu.u_npu_endpoint/engine/write_strb[1]'}.get(bus,bus)
            net = mapped_bus + '[%d]' % bit
            for sink,pin in loads[net]:
                found.append({'bit':bit,'sink':sink['instance'],'kind':sink['kind'],'pin':pin,
                              'sites':locations('u_dma/' + sink['instance'])})
        groups[bus] = {'width':32 if bus.endswith('strb') else 256,'load_pins':len(found),
                       'located_load_pins':sum(bool(x['sites']) for x in found),'edges':found}
    control = []
    for net, c in drivers.items():
        if net.startswith('ddr_write_mode') or net in ('_N710093','_N710123'):
            control.append({'net':net,'driver':c,'driver_sites':sorted(logic.get('u_dma/'+c['instance'],[])),
                            'fanout':len(loads[net]),'loads':[
                                {'instance':s['instance'],'pin':p,'sites':sorted(logic.get('u_dma/'+s['instance'],[]))}
                                for s,p in loads[net]]})
    def located_descendants(cell, path=()):
        name=cell['instance']
        if name in path or len(path)>3:
            return []
        points=locations('u_dma/'+name)
        if points:
            return [{'sink':name,'sites':points,'mapped_cell_path':list(path)+( [name] )}]
        found=[]
        for pin,net in cell['pins'].items():
            if pin in outpins:
                for sink,_ in loads[canonical(net)]:
                    found.extend(located_descendants(sink,path+(name,)))
        return found
    by_name={c['instance']:c for c in primitive}
    for group in groups.values():
        for load in group['edges']:
            load['first_located_descendants']=located_descendants(by_name[load['sink']])
    # Resolve submodule output buses down to actual mapped primitive Q pins.
    hierarchy = {}
    for inst, port, bus in [('\\g_w0_enabled.u_W0FIFO_VIDEO','O_fdma_w0data','O_fdma_w0data'),
                            ('u_wfifo_dma_w1','O_fdma_w0data','O_fdma_w1data'),
                            ('\\g_w2_enabled.u_wfifo_dma_w2','O_fdma_w0data','O_fdma_w2data')]:
        kind, pins = bindings(dma, inst)
        hierarchy[inst] = {'module':kind,'port':port,'net':pins[port]}
        child = modules(vm, [kind])[kind]
        fifo_kind,fifo_pins=bindings(child,'w0_ISPbuf_fifo')
        if canonical(fifo_pins['dout'])!=port:
            raise RuntimeError('FIFO output binding mismatch')
        cp = cells(modules(vm,[fifo_kind])[fifo_kind])
        qdrivers = output_bits(cp,outpins)
        for bit in range(256):
            source = qdrivers.get('dout[%d]'%bit)
            if not source:
                continue
            source_name='u_dma/'+inst.lstrip('\\')+'/w0_ISPbuf_fifo/'+source['instance']
            source_sites=sorted(logic.get(source_name,[]))
            source_sites+= [v['xy'] for k,v in macros.items() if k.startswith(source_name+'/gopdrm_')]
            for load in groups[bus]['edges']:
                if load['bit']!=bit:
                    continue
                distance=max((abs(x-u)+abs(y-v) for x,y in source_sites for u,v in load['sites']),default=None)
                edges.append({'bus':bus,'bit':bit,'driver':source_name,'driver_kind':source['kind'],
                              'driver_sites':source_sites,'load':load,'manhattan_sites':distance})
    writer_drivers=output_bits(cells(selected['p125_mirror_writeback']),outpins)
    for bus,port in [('I_NW_data','nw_data'),('I_NW_strb','nw_strb')]:
        for load in groups[bus]['edges']:
            source=writer_drivers.get(port+'[%d]'%load['bit'])
            if source:
                source_name='g_npu.u_npu_endpoint/engine/chain_writer/'+source['instance']
                source_sites=sorted(logic.get(source_name,[]))
                distance=max((abs(x-u)+abs(y-v) for x,y in source_sites for u,v in load['sites']),default=None)
                downstream=[dict(d,manhattan_from_source=max(
                    (abs(x-u)+abs(y-v) for x,y in source_sites for u,v in d['sites']),default=None))
                    for d in load['first_located_descendants']]
                edges.append({'bus':bus,'bit':load['bit'],'driver':source_name,'driver_kind':source['kind'],
                              'driver_sites':source_sites,'load':load,'manhattan_sites':distance,
                              'located_descendant_paths':downstream})
    _, ui = bindings(dma, 'u_uiFDMA')
    _, top_dma = bindings(selected[TOP], 'u_dma')
    endpoint_kind,ep_ports=bindings(selected[TOP],'\\g_npu.u_npu_endpoint')
    endpoint=modules(vm,[endpoint_kind])[endpoint_kind]
    engine_kind,eng_ports=bindings(endpoint,'engine')
    engine=modules(vm,[engine_kind])[engine_kind]
    _,writer_ports=bindings(engine,'chain_writer')
    lineage={}
    for what in ('data','strb'):
        width=256 if what=='data' else 32
        # Preserve all four exact bindings: each expression is checked by position.
        key='g_npu.u_npu_endpoint/engine/write_'+what+'[1]'
        lineage[what]={'top_dma':top_dma[key], 'top_endpoint':ep_ports['engine/write_'+what+'[1]'],
                       'endpoint_engine':eng_ports['write_'+what+'[1]'], 'engine_chain_writer':writer_ports['nw_'+what]}
        def expression_bits(value):
            normalized=canonical(value)
            if normalized.startswith('{'):
                return normalized.strip('{}').split(',')
            return [normalized+'[%d]'%i for i in range(width-1,-1,-1)]
        if expression_bits(lineage[what]['top_dma'])!=expression_bits(lineage[what]['top_endpoint']):
            raise RuntimeError('top data binding mismatch')
        if expression_bits(lineage[what]['endpoint_engine'])!=expression_bits('engine/write_'+what+'[1]'):
            raise RuntimeError('endpoint engine data binding mismatch')
        if expression_bits(lineage[what]['engine_chain_writer'])!=expression_bits('write_'+what+'[1]'):
            raise RuntimeError('engine writer data binding mismatch')
        lineage[what]['status']='PASS_EXACT_BIT_ORDER_PORT_BINDINGS'
    bridge_paths=[]
    if (ROOT/'readonly_bridge/bridge.pcf').exists():
        bridge_kind,bridge_ports=bindings(selected[TOP],'u_ddr_axi_cdc')
        if bridge_ports['s_wdata_i']!=top_dma['O_fdma_wdata'] or bridge_ports['s_wstrb_i']!=top_dma['O_fdma_wstrb']:
            raise RuntimeError('DMA-to-bridge payload binding mismatch')
        bridge=modules(vm,[bridge_kind])[bridge_kind]
        channel_kind,ch_ports=bindings(bridge,'u_w')
        channel=modules(vm,[channel_kind])[channel_kind]
        fifo_kind,fifo_ports=bindings(channel,'u_fifo')
        if canonical(fifo_ports['wr_data'])!='wr_payload_i':
            raise RuntimeError('CDC FIFO payload binding mismatch')
        packed=canonical(ch_ports['wr_payload_i']).strip('{}').split(',')
        expected=['s_wdata_i[%d]'%i for i in range(255,-1,-1)]+['s_wstrb_i[%d]'%i for i in range(31,-1,-1)]+['s_wlast_i']
        if packed!=expected: raise RuntimeError('CDC data/strobe/last packing mismatch')
        fifo_cells=cells(modules(vm,[fifo_kind])[fifo_kind])
        sinks={}
        for cell in fifo_cells:
            for pin,value in cell['pins'].items():
                if not pin.startswith('DI'): continue
                for token in value.strip('{}').split(','):
                    match=re.fullmatch(r'wr_data\[(\d+)\]',canonical(token))
                    if match: sinks[int(match[1])]=(cell,pin)
        for edge in edges:
            if edge['bus'] not in ('I_NW_data','I_NW_strb'): continue
            payload_bit=edge['bit']+(33 if edge['bus']=='I_NW_data' else 1)
            sink,pin=sinks[payload_bit]
            sink_name='u_ddr_axi_cdc/u_w/u_fifo/'+sink['instance']
            points=locations(sink_name)
            distance=max((abs(x-u)+abs(y-v) for x,y in edge['driver_sites'] for u,v in points),default=None)
            bridge_paths.append({'bus':edge['bus'],'bit':edge['bit'],'source':edge['driver'],
                                 'source_sites':edge['driver_sites'],'dma_mux_cell':edge['load']['sink'],
                                 'consumer':sink_name,'consumer_kind':sink['kind'],'consumer_pin':pin,
                                 'payload_bit':payload_bit,'consumer_sites':points,'endpoint_manhattan_sites':distance})
    record={'scope':'MAPPED_PRIMITIVE_PORTS_AND_EXISTING_PLACED_SITES_NOT_ROUTER_NET_CAUSALITY',
            'input_sha256':{str(vm):sha(vm)}, 'write_mux_data':output_cone(primitive,
              ['O_fdma_wdata[%d]'%i for i in range(256)],logic,'u_dma/'),
            'write_mux_strobe':output_cone(primitive,['O_fdma_wstrb[%d]'%i for i in range(32)],logic,'u_dma/'),
            'input_loads':groups,'encoded_controls':control,'source_hierarchy':hierarchy,'npu_data_lineage':lineage,
            'source_register_edges':edges,'located_source_edge_distance':stats([e['manhattan_sites'] for e in edges if e['manhattan_sites'] is not None]),
            'chain_writer_via_dma_to_cdc_ram':bridge_paths,
            'chain_writer_via_dma_endpoint_distance':stats([e['endpoint_manhattan_sites'] for e in bridge_paths if e['endpoint_manhattan_sites'] is not None]),
            'uiFDMA_ports':{k:v for k,v in ui.items() if 'wdata' in k.lower() or 'wstrb' in k.lower() or 'wvalid' in k.lower()},
            'soc_dma_ports':{k:v for k,v in top_dma.items() if k.startswith('I_NW') or k.startswith('M_AXI_W')},
            'limitations':['No Router blocked-net list was exported by interrupted Route.',
                           'Physical aliases may be missing; missing positions remain missing.',
                           'Mapped NPU payload is direct chain_writer data through checked hierarchical aliases; UI transaction arbitration controls grants/take, not a surviving second data mux.',
                           'Chain writer-to-CDC distance spans the intervening combinational DMA mux. It is an endpoint geometric lower bound, not a measured single-net or routed distance.']}
    write(EVIDENCE/'CONNECTIVITY.json',record)
    print(json.dumps({'source_distance':record['located_source_edge_distance'],
                      'loads':{k:{n:v for n,v in d.items() if n!='edges'} for k,d in groups.items()},
                      'controls':[{k:v for k,v in c.items() if k not in ('loads','driver')} for c in control]},indent=2))


def run(cmd, out, name, budget):
    start=time.monotonic()
    with (out/(name+'.log')).open('wb') as log:
        code=subprocess.run([str(x) for x in cmd],cwd=out,stdout=log,stderr=subprocess.STDOUT,timeout=budget).returncode
    return {'command':[str(x) for x in cmd],'exit_code':code,'seconds':round(time.monotonic()-start,3),
            'log_sha256':sha(out/(name+'.log'))}


def directed():
    previous=EVIDENCE/'DIRECTED.json'
    if previous.exists():
        index=1
        while (EVIDENCE/('DIRECTED_PREVIOUS_%d.json'%index)).exists(): index+=1
        shutil.copy2(previous,EVIDENCE/('DIRECTED_PREVIOUS_%d.json'%index))
    record={'status':'PENDING','qualification':'MODULE_PROTOCOL_DDR_MODEL_NOT_FULL74_OR_PHYSICAL','runs':{}}
    for variant,source in [('baseline',ROOT/'baseline.v'),('candidate',ROOT/'DMA4DDR_ctrl_v1.v')]:
        out=ROOT/('directed_'+variant+'_r3')
        out.mkdir(exist_ok=False)
        tb=(PROJECT/'snapshot/npu/tests/tb_shared_dma.sv').read_text(encoding='utf-8')
        tb=replace_once(tb,'  $finish;', '''  begin integer f; f=$fopen("completion.txt","w");
   $fdisplay(f,"SHARED_DMA_PASS");$fclose(f);end
  $finish;''')
        # The monitor samples AXI payload before NBA updates, matching the actual handshake edge.
        tb=replace_once(tb,' integer i,j,b0;', ''' reg held_w=0;reg [288:0] saved_w;
 integer w_stalls=0,owner_checks=0;
 always @(posedge ui_clk) if(ui_rst_n)begin
  if(held_w && (!ram.wvalid || {ram.wlast,ram.wstrb,ram.wdata}!==saved_w))
   $fatal(1,"AXI write payload changed while WREADY low");
  held_w<=ram.wvalid&&!ram.wready;
  saved_w<={ram.wlast,ram.wstrb,ram.wdata};
  if(ram.wvalid&&!ram.wready)w_stalls<=w_stalls+1;
  if(ram.u_ddr.npu_write_owner && ram.u_ddr.ddr_write_mode!=4)
   $fatal(1,"NPU owner disagrees with write selector");
  owner_checks<=owner_checks+1;
 end else held_w<=0;
 integer i,j,b0;''')
        tb=replace_once(tb,'  $display("SHARED_DMA_PASS checks=',
                          '  if(w_stalls<10 || owner_checks<100)$fatal(1,"vacuous AXI checks");\n  $display("DMA_OWNER_AXI_PASS stalls=%0d checks=%0d",w_stalls,owner_checks);\n  $display("SHARED_DMA_PASS checks=')
        (out/'tb_shared_dma.sv').write_text(tb,encoding='utf-8')
        sources=[source]+[DDR/n for n in DEPS]+[PROJECT/'snapshot/source/ethernet/async_fifo_gray.v',
                   PROJECT/'snapshot/source/cdc/axi_cdc_channel.v',
                   PROJECT/'snapshot/npu/integration/npu_shared_dma.sv',
                   PROJECT/'snapshot/npu/tests/shared_dma_fixture.sv',out/'tb_shared_dma.sv']
        if not all(p.is_file() for p in sources):
            raise RuntimeError('missing production simulation dependency')
        ini=out/'modelsim.ini'
        ini.write_text('[Library]\nwork = '+(out/'work').as_posix()+'\n')
        steps=[]
        for cmd,name,budget in [([BIN/'vlib.exe','work'],'vlib',30),
              ([BIN/'vlog.exe','-sv','-modelsimini',ini,'-work','work']+sources,'compile',90),
              ([BIN/'vsim.exe','-batch','-modelsimini',ini,'-onfinish','stop','work.tb_shared_dma',
                '-do',result_gate('SHARED_DMA_PASS',out/'completion.txt')],'run',120)]:
            steps.append(run(cmd,out,name,budget))
            if steps[-1]['exit_code']:
                break
        passed=len(steps)==3 and all(s['exit_code']==0 for s in steps)
        text=(out/'run.log').read_text(errors='replace') if (out/'run.log').exists() else ''
        passed=passed and 'SHARED_DMA_PASS checks=' in text and 'DMA_OWNER_AXI_PASS' in text and not re.search(r'\*\* (Fatal|Error)',text)
        record['runs'][variant]={'passed':passed,'steps':steps,'inputs_sha256':{str(p):sha(p) for p in sources},
                                'markers':[s for s in text.splitlines() if 'PASS' in s]}
        write(EVIDENCE/'DIRECTED.json',record)
        print(variant,'PASS' if passed else 'FAIL',record['runs'][variant]['markers'][-4:],flush=True)
        if not passed:
            break
    record['status']='PASS_MODULE_PROTOCOL' if len(record['runs'])==2 and all(r['passed'] for r in record['runs'].values()) else 'FAIL'
    write(EVIDENCE/'DIRECTED.json',record)
    return record['status'].startswith('PASS')


def synth(variant, soc=False):
    directed=json.loads((EVIDENCE/'DIRECTED.json').read_text())
    if directed['status']!='PASS_MODULE_PROTOCOL':
        raise RuntimeError('directed gate failed')
    source=ROOT/('baseline.v' if variant=='baseline' else 'DMA4DDR_ctrl_v1.v')
    label=variant+('_soc_config' if soc else '')
    out=ROOT/('synth_'+label)
    out.mkdir(exist_ok=False)
    enabled=out/'DMA4DDR_ctrl_v1.v'
    configured=replace_once(source.read_text(encoding='utf-8'),
                            'parameter integer ENABLE_NPU = 0,','parameter integer ENABLE_NPU = 1,')
    parameters={'ENABLE_NPU':1}
    if soc:
        parameters.update(AXI_ADDR_WIDTH=30,W0_PACKET_MODE=1,R0_FRAME_DESCRIPTOR_ENABLE=1,
                          ENABLE_W3=0,ENABLE_R1=0,ENABLE_R4=0,W0_XSIZE=1280,W0_XSTRIDE=1280,
                          W0_YSIZE=720,R0_XSIZE=1280,R0_XSTRIDE=1280,R0_YSIZE=720)
        for name,value in parameters.items():
            configured,count=re.subn(r'(parameter integer '+name+r'\s*=\s*)\d+',
                                      lambda m:m[1]+str(value),configured)
            if count!=1: raise RuntimeError('parameter declaration changed: '+name)
    enabled.write_text(configured,encoding='utf-8')
    fdc=out/'dma.fdc'
    fdc.write_text(('create_clock -name cpu125 -period 8 [get_ports {I_ui_clk M_AXI_ACLK I_W1_wclk I_W2_wclk I_R2_rclk I_R3_rclk}]\n'
                   'create_clock -name video125 -period 8 [get_ports I_W0_wclk]\n'
                   'create_clock -name pixel74 -period 13.468 [get_ports I_R0_rclk]\n') if soc else
                  'create_clock -name ui -period 5.882 [get_ports I_ui_clk]\n')
    sources=[enabled]+[DDR/n for n in DEPS]
    # Keep every existing client, including NPU; baseline/candidate use the same defaults.
    script='''create_project {%s} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
%s
add_constraint {%s}
set_option -options {top_module DMA4DDR_ctrl_v1 top_library work verilog_standard SystemVerilog compiler_directives {SYNTHESIS=1} loop_limit 8192} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 100 nworst 2 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize -timeout 10
save_project
exit
'''%((out/'dma.pds').as_posix(),'\n'.join('add_design {'+p.as_posix()+'} -library work' for p in sources),fdc.as_posix())
    (out/'run.tcl').write_text(script)
    step=run([PDS,'-file',out/'run.tcl'],out,'pds',660)
    text=(out/'pds.log').read_text(errors='replace')
    resource={}
    for key,pattern in [('lut',r'Total LUTs:\s+(\d+)'),('lutram',r'LUTs as dram:\s+(\d+)'),
                        ('ff',r'Total Registers:\s+(\d+)'),('drm',r'Total DRMs =\s+([\d.]+)'),('apm',r'Total APMs =\s+([\d.]+)')]:
        matches=re.findall(pattern,text)
        if matches: resource[key]=float(matches[-1])
    vm=out/'prj_tasks/syn_1/synthesize/DMA4DDR_ctrl_v1_syn.vm'
    result={'status':'PASS_SYNTHESIS_ONLY' if step['exit_code']==0 and len(resource)==5 and vm.exists() else 'FAIL',
            'resources':resource,'step':step,'source_sha256':sha(source),
            'scope':'FULL_DMA_MODULE_SOC_PARAMETER_CONFIGURATION_NOT_SOC' if soc else 'FULL_DMA_MODULE_DEFAULT_CLIENTS_ENABLE_NPU1_NOT_SOC',
            'configuration_transform':'Identical default-parameter substitutions on both isolated inputs; formal RTL unchanged.',
            'parameter_defaults':parameters,
            'inputs_sha256':{str(p):sha(p) for p in sources+[fdc,out/'run.tcl']}}
    if vm.exists():
        p=cells(modules(vm,['DMA4DDR_ctrl_v1'])['DMA4DDR_ctrl_v1'])
        result['data_cone']=output_cone(p,['O_fdma_wdata[%d]'%i for i in range(256)],{},'')
        result['strobe_cone']=output_cone(p,['O_fdma_wstrb[%d]'%i for i in range(32)],{},'')
        result['owner_registers']=[c for c in p if c['kind'].startswith('GTP_DFF') and c['instance'].startswith('write_owner_oh')]
        result['mapped_vm']={'path':str(vm),'sha256':sha(vm)}
    write(EVIDENCE/('MODULE_'+label.upper()+'.json'),result)
    print(json.dumps({k:v for k,v in result.items() if k in ('status','resources','step')},indent=2),flush=True)


def archive():
    """Preserve completed inputs/results before pruning rebuildable work libraries."""
    dest = ROOT / 'archive'
    dest.mkdir(exist_ok=True)
    rows = []

    def retain(path, copy_to=None):
        path = Path(path)
        digest = sha(path)
        if copy_to:
            target = dest / copy_to
            target.parent.mkdir(parents=True, exist_ok=True)
            if target.exists() and sha(target) != digest:
                raise RuntimeError('archive collision: ' + str(target))
            shutil.copy2(path, target)
            if sha(target) != digest:
                raise RuntimeError('archive verification failed')
        else:
            target = path
        rows.append({'source':str(path), 'retained':str(target),
                     'bytes':path.stat().st_size, 'sha256':digest})

    directed_result = json.loads((EVIDENCE/'DIRECTED.json').read_text())
    if directed_result['status'] != 'PASS_MODULE_PROTOCOL':
        raise RuntimeError('final protocol result missing')
    for run_result in directed_result['runs'].values():
        for name, digest in run_result['inputs_sha256'].items():
            path = Path(name)
            if sha(path) != digest:
                raise RuntimeError('simulation input changed: ' + name)
            retain(path, 'inputs/' + digest + path.suffix)
    for path in [ROOT/'baseline.v', ROOT/'DMA4DDR_ctrl_v1.v', Path(__file__)]:
        retain(path, 'sources/' + path.name)
    for label in ['directed_baseline','directed_baseline_r2',
                  'directed_baseline_r3','directed_candidate_r3','readonly_bridge']:
        for path in (ROOT/label).iterdir():
            if path.is_file():
                retain(path, label+'/'+path.name)
    for label in ['baseline','candidate','baseline_soc_config','candidate_soc_config']:
        folder = ROOT/('synth_'+label)
        for name in ['DMA4DDR_ctrl_v1.v','dma.fdc','run.tcl','pds.log','dma.pds']:
            retain(folder/name)
        syn = folder/'prj_tasks/syn_1/synthesize'
        for path in syn.iterdir():
            if path.is_file() and (path.suffix in ('.snr','.vm','.adf','.netlist','.ccr') or
                                   path.name == 'apm_drm_hrm_lutram_utilization.log'):
                retain(path)
    physical = [BASE/('prj_tasks/syn_1/synthesize/'+TOP+'_syn.vm'),
                BASE/('prj_tasks/pnr_1/place_route/'+TOP+'_plc.adf'),
                BASE/'capacity_soc.pds']
    physical += sorted((LAB/'experiments/capture_fanout_r1/read_only_physical_exports').glob('*.pcf'))
    physical += [ROOT/'readonly_bridge/bridge.pcf']
    for path in physical:
        retain(path)
    raw_path = dest/'CONNECTIVITY_RAW.json'
    if not raw_path.exists():
        connectivity_result = json.loads((EVIDENCE/'CONNECTIVITY.json').read_text())
        connectivity_result['input_sha256'] = {str(p):sha(p) for p in physical}
        write(raw_path, connectivity_result)
    else:
        connectivity_result = json.loads(raw_path.read_text())
    for path, digest in connectivity_result['input_sha256'].items():
        if sha(Path(path)) != digest:
            raise RuntimeError('physical input changed: '+path)
    retain(raw_path)
    summary = {key:connectivity_result[key] for key in (
        'scope','input_sha256','located_source_edge_distance',
        'chain_writer_via_dma_endpoint_distance','npu_data_lineage','limitations')}
    summary['raw'] = {'path':str(raw_path),'sha256':sha(raw_path)}
    summary['write_mux_data'] = {k:v for k,v in connectivity_result['write_mux_data'].items()
                                 if k in ('unique_primitive_cells','max_dfs_depth_upper_bound')}
    summary['write_mux_strobe'] = {k:v for k,v in connectivity_result['write_mux_strobe'].items()
                                   if k in ('unique_primitive_cells','max_dfs_depth_upper_bound')}
    write(EVIDENCE/'CONNECTIVITY.json', summary)
    index = {'status':'PASS_ARCHIVED_INPUTS_LOGS_NETLISTS_HASHED',
             'source_commit':subprocess.check_output(['git','rev-parse','HEAD'],cwd=REPO,text=True).strip(),
             'scope':'NO_EDA_RERUN_NO_PHYSICAL_DATABASE_REMOVAL', 'files':rows,
             'reproduction':'py tools/run_c10_dma_owner.py <stage> --root <fresh-experiment-directory> --evidence <fresh-evidence-directory>; stages prepare,directed,synth-baseline --soc-config,synth-candidate --soc-config',
             'formal_dma_unchanged':sha(DDR/'DMA4DDR_ctrl_v1.v') == sha(ROOT/'baseline.v')}
    if not index['formal_dma_unchanged']:
        raise RuntimeError('formal DMA changed')
    write(EVIDENCE/'ARCHIVE_INDEX.json', index)
    print(json.dumps({'status':index['status'],'retained_files':len(rows),
                      'formal_dma_unchanged':True},indent=2))


def main():
    global ROOT, EVIDENCE
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('stage',choices=['prepare','connectivity','directed','synth-baseline','synth-candidate','export-bridge','archive'])
    ap.add_argument('--soc-config',action='store_true',help='Use actual SoC DMA parameters instead of all-client defaults')
    ap.add_argument('--root',type=Path,help='Fresh isolated experiment directory for reproduction')
    ap.add_argument('--evidence',type=Path,help='Fresh evidence directory for reproduction')
    args=ap.parse_args()
    if args.root: ROOT=args.root.resolve()
    if args.evidence: EVIDENCE=args.evidence.resolve()
    if args.stage=='prepare': prepare()
    elif args.stage=='connectivity': connectivity()
    elif args.stage=='directed': return 0 if directed() else 1
    elif args.stage=='export-bridge': export_bridge()
    elif args.stage=='archive': archive()
    else: synth(args.stage.split('-')[1],args.soc_config)
    return 0


if __name__=='__main__':
    raise SystemExit(main())
