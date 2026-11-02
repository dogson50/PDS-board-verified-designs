"""Archive bounded diagnostic evidence; no remote, serial, or implementation actions."""
import difflib
import importlib.util
import json
from pathlib import Path
import re
import shutil
import subprocess

HERE=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('diag_build',HERE/'video_diag.py')
b=importlib.util.module_from_spec(spec);spec.loader.exec_module(b)
spec=importlib.util.spec_from_file_location('diag_decode',HERE/'video_diag_decode.py')
d=importlib.util.module_from_spec(spec);spec.loader.exec_module(d)
OUT=b.BASE/'video_diag_r8'
EVIDENCE=b.REPO/'evidence/C10_RC2_VIDEO_DIAG_20261102'

def main():
    evidence=EVIDENCE
    evidence.mkdir(exist_ok=False)
    result=json.loads(b.read(OUT/'RESULT.json'))
    if result['status']!='PASS_DIRECTED_DIAGNOSTICS_NOT_BOARD_ROOTCAUSE':raise RuntimeError('no qualified diagnostic')
    ov=json.loads(b.read(OUT/'OVERLAY.json'))
    for path,digest in ov['locked'].items():
        if b.sha(path)!=digest:raise RuntimeError('frozen changed: '+path)
    raw=evidence/'raw';raw.mkdir()
    archived=[];external=[];runs=[]
    for attempt in range(1,9):
        folder=b.BASE/('video_diag_r'+str(attempt))
        if not folder.exists():continue
        state=json.loads(b.read(folder/'RESULT.json')) if (folder/'RESULT.json').exists() else {
          'status':'PREPARATION_FAILED_BEFORE_SIMULATION',
          'first_failure':'Python3.8 Path.write_text does not support newline; observed traceback; no RTL compiled'}
        runs.append({'attempt':attempt,'path':str(folder),'status':state['status'],
                     'first_failure':state.get('first_failure')})
        for path in sorted(folder.rglob('*')):
            if not path.is_file() or path.suffix not in ['.json','.log','.sv','.v','.do','.txt','.c','.bin','.elf','.S','.ld']:
                continue
            if any(part in ['work','tmp_ascii'] for part in path.relative_to(folder).parts):continue
            external.append({'path':str(path),'bytes':path.stat().st_size,'sha256':b.sha(path)})
        files=['RESULT.json','compile.log'] if attempt!=8 else [
          'RESULT.json','compile.log','firmware.log','image.log','tb_video_diag.log','tb_video_diag_cdc.log',
          'snapshots_uart.txt','DECODED.json','tb_video_diag.done','tb_video_diag_cdc.done','snapshot.bin']
        for name in files:
            origin=folder/name
            if not origin.exists():continue
            target=raw/('r'+str(attempt)+'_'+name)
            shutil.copy2(origin,target)
            if b.sha(target)!=b.sha(origin):raise RuntimeError('archive mismatch')
            archived.append({'path':str(target.relative_to(evidence)),'origin':str(origin),
                             'bytes':target.stat().st_size,'sha256':b.sha(target)})
    patch=[]
    for name,row in ov['edits'].items():
        patch += list(difflib.unified_diff(b.read(Path(row['origin'])).splitlines(True),
                       b.read(OUT/'source'/name).splitlines(True),fromfile='a/'+name,tofile='b/'+name))
    b.write(evidence/'overlay.patch',''.join(patch))
    b.write(evidence/'INDEX.json',json.dumps({'archived':archived,'external_preserved':external,'preparation_and_validation_states':runs},indent=2)+'\n')
    sources={str(p):b.sha(p) for p in [HERE/n for n in ['vision_video_diag.sv','video_diag.py','video_diag_snapshot.c',
           'tb_video_diag.sv','tb_video_diag_cdc.sv','video_diag_decode.py','finalize_video_diag.py']]}
    # Signal origins are indexed against the immutable baseline, not module-name guesses.
    anchors={
      'ethernet_video_link.sv':['u_pc_rgmii_rx (','u_staged_fcs_monitor (','u_gmii_packet_cdc (','u_pc_gmii_fcs_monitor (','u_mac_packet_filter (','u_pc_video_udp_rx ('],
      'pc_w0_admission.sv':['wire do_abort =','assign debug_word =','if (aborted) begin'],
      'WFIFO_VIDEO.v':['assign O_diag_full','assign O_diag_input','assign O_diag_state','O_abort_done_toggle<=~','O_W0_frame_error<=frame_write_error'],
      'DMA4DDR_ctrl_v1.v':['assign I_fdma_w0valid=','u_W0FIFO_VIDEO (','I_R0_frame_done','M_AXI_BRESP'],
      'RFIFO_VIDEO.v':['if (I_R0_frame_done) begin','r0_committed_valid))','assign        O_R0_tvalid','assign       R0_pop'],
      'colorbar2hdmi_ddr_test_125.sv':['assign video_w0_tvalid','if (diag_w0_done)','hdmi_readout #(','assign pixclk_out ='],
      'vision_soc_endpoint.sv':['npu_mmio_cdc control_cdc','default:n_rd_data='],
    }
    signal_origins=[]
    for name,patterns in anchors.items():
        p=b.FROZEN/'source'/name
        lines=b.read(p).splitlines()
        for pattern in patterns:
            found=[{'line':i+1,'text':line.strip()} for i,line in enumerate(lines) if pattern in line]
            if not found:raise RuntimeError('unmatched source anchor: '+name+' '+pattern)
            signal_origins.append({'source':str(p),'sha256':b.sha(p),'anchor':pattern,'matches':found})
    schema={'cpu_base':'0x10003000','trigger_read':'0x800','status':'0x804: bit0 busy,bit1 valid,bit2 failed',
      'generation':'0x808','ack_mask':'0x80c: rx,parser,UI,pixel bits0..3',
      'shape':'0x810=0x090f1a0b','timeout_mask':'0x814: retained even after late ACK',
      'banks':{hex(base):{hex(base+i*4):name for i,name in enumerate(names)} for base,names in d.SCHEMA.items()},
      'semantics':{'W0_native':'bit0 native take,bit1 native error,bit2 busy,bit3 request,bit4 W0 owner; bits7:5 zero',
       'W0_address':'W0_BASEADDR+{O_fdma_w0bufn,W0_addr}; real active buffer, not last retired buffer',
       'W0_flags_bank':'bits7:0 native flags,bits15:8 last retired buffer',
       'R0_sequence':'last actual take with valid descriptor; zero/seen=0 before first take',
       'R0_flags':'bit0 valid,1 ready,2 request,3 descriptor_valid,4 tx_init_done synchronized,5 DDR PHY init_fail synchronized,6 sequence_seen',
       'R0_request_cycles':'high cycles, NOT number of request edges',
       'counts':'observer event counters saturate at 0xffffffff; inherited counters retain original reset/wrap semantics; subtract only same epoch',
       'ticks':'local 32-bit wrapping timestamps; no exact global ordering',
       'read_only':'read0x800 affects observer only; no hardware write, clear, FIFO reset or datapath signal output'},
      'source_origins':signal_origins}
    b.write(evidence/'REGISTER_MAP.json',json.dumps(schema,indent=2)+'\n')
    log=b.read(OUT/'tb_video_diag.log')
    warnings=re.findall(r'\((vopt-\d+)\)',log)
    warning_counts={code:warnings.count(code) for code in sorted(set(warnings))}
    decoded=d.compare(d.parse(b.read(OUT/'snapshots_uart.txt'))[0],d.parse(b.read(OUT/'snapshots_uart.txt'))[1],5120)
    if not decoded['complete_counter_chain']:raise RuntimeError('final decoder failed')
    row={'status':'KEEP_DIAGNOSTIC_FOR_ONE_ISOLATED_IMPLEMENTATION_PROPOSAL_NOT_EXECUTED',
      'baseline_commit':subprocess.check_output(['git','rev-parse','HEAD'],cwd=b.REPO,text=True).strip(),
      'baseline_bitstream_sha256':'fae3063ecb407b2506f81bfc4a14d926e47ea81f7bf50267abf94125822c2b3d',
      'baseline_adf_sha256':'1af6bf51138c90e1e2f6048644cb2f73bc2da4e9038fda48752ca02ad319f811',
      'experiment':str(OUT),'qualified_run_result_sha256':b.sha(OUT/'RESULT.json'),
      'scope':'REAL_FROZEN_PACKET/FCS/ADMISSION/W0_AXI_RAM/R0/MMIO_CDC_DIRECTED_SIMULATION; 1280x4 bounded height, clocks asynchronous. No PHY pin model, CPU execution, full720p, PDS, or BOARD claim.',
      'checks':[line[2:] for line in log.splitlines() if line.startswith('# VIDEO_DIAG_')],
      'cdc':'31 generic mailbox captures, held stability, async reset; integrated all-domain ACK, repeated snapshot, busy trigger rejection, absentRX timeout/lateACK failstop',
      'unknown_rejection':'r7 raw log exposed invalid empty R0 descriptor head; r8 observer latches only accepted valid sequence; every MMIO response rejects X/Z',
      'firmware':result['firmware'],'decoder':decoded,
      'warnings':{'codes':warning_counts,'classification':'18 vopt-2241: disabled fixture zero constants use32bits;10 vopt-2685 and32 vopt-2718: omitted output-only FIFO occupancy/completion/debug and fixture response ports. No missing input; no observer warning. Raw retained. SRAM linker RWX and WSL proxy warnings do not qualify CPU execution.'},
      'edits':ov['edits'],'source_sha256':sources,
      'frozen_candidate_files_verified_unchanged':len(ov['locked']),
      'hardware_root_cause':'UNRESOLVED: board measured correct prefix5760 only; frozen image has no diagnostic CPU page. Directed faults are not board root-cause proof.',
      'cost':'Static estimate about3.2k FF for counters/held banks/control, plus mux/counter LUT; no functional APM/DRM added. Not PDS measured. No changed functional bus/arbiter/FIFO/commit.',
      'board_actions':0,'synthesis_place_route_bitgen':0,'active_run':None,
      'next':'One isolated sameSeed5/decon1 diagnostic implementation proposed in SUMMARY_CN.md; programming requires new explicit approval after new artifacts/STA/identity checks.'}
    b.write(evidence/'RESULT.json',json.dumps(row,indent=2)+'\n')
    print(json.dumps({'status':row['status'],'archive_files':len(archived),'external_files':len(external),
                      'frozen_unchanged':len(ov['locked']),'warning_counts':warning_counts},indent=2))

if __name__=='__main__':main()
