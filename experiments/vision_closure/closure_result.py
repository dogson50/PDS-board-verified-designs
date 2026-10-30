"""Collect existing physical and SD results; never launch an EDA/test process."""
from pathlib import Path
import re
import shutil
import subprocess
import run as c
import timing


def main():
    c.verify()
    raw=c.read(c.EVIDENCE/'MATCHED_ROUTE_TIMING.json')
    bounded=c.read(c.EVIDENCE/'MATCHED_ROUTE_CORRECTED_TIMING.json')
    final=c.read(c.EVIDENCE/'MATCHED_ROUTE_OPTIMIZE_CORRECTED_TIMING.json')
    route=c.read(c.EVIDENCE/'MATCHED_ROUTE.json')
    optimize=c.read(c.EVIDENCE/'MATCHED_HOLD_OPTIMIZE.json')
    if optimize['status']!='PASS_HOLD_OPTIMIZE_TOOL_NOT_STA':
        raise RuntimeError('hold optimization incomplete')
    for record in [route,optimize]:
        for item in record['artifacts']:
            if c.sha(item['path'])!=item['sha256']:
                raise RuntimeError('physical artifact changed')
    root=Path(final['database_root'])
    extras={}
    for corner in ['slow','fast']:
        for check in ['mpw','skew','path_max_skew']:
            path=root/('report_timing_'+corner+'_'+check+'.db')
            tables=timing.tables(path)
            # The first table is the actual summary. Nested path-detail tables
            # stay in the immutable external timing DB, not the progress JSON.
            rows=tables[0]['rows']
            extras[corner+'/'+check]={'sha256':c.sha(path),'path':str(path),'rows':rows}
    fmax=root/'report_timing_fmax.db'
    extras['fmax']={'sha256':c.sha(fmax),'path':str(fmax),'tables':timing.tables(fmax)}
    failing_extra=[]
    for key,item in extras.items():
        for row in item.get('rows',[]):
            if any(int(row.get(label,'0')) for label in ['Failing Endpoints','Failing End Point']):
                failing_extra.append([key,row])
            if key.endswith('path_max_skew') and row.get('Slack') and float(row['Slack'])<0:
                failing_extra.append([key,row])
    pairs=[('RGMII_POINTER','phy0_rxc','ref_clk','setup'),
           ('RGMII_POINTER_REVERSE','ref_clk','phy0_rxc','setup'),
           ('DDR_AXI_FIFO','soc_clk_125','ddrphy_sysclk','hold'),
           ('NATIVE_IRQ_FIFO','npu_clk_50','soc_clk_125','hold'),
           ('DDR_PHY_1','ddrphy_sysclk','phy_dq_sysclk_1','hold'),
           ('DDR_PHY_0','ddrphy_sysclk','phy_dq_sysclk_0','hold'),
           ('DDR_SAME_DOMAIN','ddrphy_sysclk','ddrphy_sysclk','hold')]
    matrix=[]
    for family,launch,capture,check in pairs:
        row={'family':family,'clocks':[launch,capture],'check':check,'corners':{}}
        for corner in ['slow','fast']:
            row['corners'][corner]={}
            for label,record in [('raw',raw),('precise_cdc',bounded),('hold_repaired',final)]:
                found=[v for v in record['summaries'][corner+'/'+check]
                       if v['Launch Clock']==launch and v['Capture Clock']==capture]
                if not found and label!='raw' and family in ['DDR_AXI_FIFO','NATIVE_IRQ_FIFO']:
                    row['corners'][corner][label]={'status':'NO_REMAINING_HOLD_PATH_IN_THIS_CLOCK_PAIR_AFTER_PRECISE_BOUNDARY_EXCEPTION; not a positive margin'}
                    continue
                if len(found)!=1:
                    raise RuntimeError('missing/ambiguous timing group '+family)
                row['corners'][corner][label]=found[0]
        row['method']='ACTUAL_ROUTE_HOLD_REPAIR_NO_PHY_PHASE_OR_MULTICYCLE_CHANGE' if family.startswith('DDR_PHY') or family=='DDR_SAME_DOMAIN' else 'PROVEN_FIRST_STAGE_OR_OWNED_FIFO_DATAPATH_BOUND_ONLY; stage2 and same-domain paths retained'
        matrix.append(row)
    result={'status':'REPORTED_MULTICORNER_AND_SKEW_PASS_IO_SIGNOFF_BLOCKED' if not any(final['failing_clock_pairs'].values()) and not failing_extra else 'FAIL_TIMING',
            'source_commit':subprocess.check_output(['git','rev-parse','HEAD'],cwd=c.REPO,text=True).strip(),
            'matrix':matrix,'extra_checks':extras,'extra_failures':failing_extra,
            'synthesis_resources':route['resources'],'postroute_grid_usage':{'drm_sites':245,'apm_sites':79},
            'postroute_count_basis':'PDS utilization: DRM36K230 + DRM18K23 = 241.5; APM156; physical logic/constant/bypass/memory LUT categories differ from synthesis totals',
            'optimized_database':next(v for v in optimize['artifacts'] if v['path'].endswith('_pnr.adf')),
            'original_route_sha256':c.read(c.OUT/'BASELINE_LOCK.json')['routed_sha256'],
            'constraints':[{'path':str(c.REPO/'experiments/vision_closure'/p),'sha256':c.sha(c.REPO/'experiments/vision_closure'/p)} for p in ['cdc_boundaries.fdc','irq_boundary.fdc']],
            'constraint_entry':'Final STA explicitly sources exact CDC boundaries after open_design route_optimize. SCF Map did not replace the external Place embedded timing. No persistence or green default GUI claim.',
            'io_issues':{'no_input_delay':47,'no_output_delay':112,'audit':'IO_AUDIT.json','status':'NO_WAIVERS_ADDED_EXTERNAL_CONTRACT_REVIEW_REQUIRED'},
            'bitstream':'NOT_GENERATED_IO_AND_DRC_SIGNOFF_REQUIRED','board':'NOT_RUN'}
    matrix_file=c.EVIDENCE/'STA_CLOSURE_MATRIX.json'
    archive=c.OUT/'evidence_archive/STA_CLOSURE_MATRIX_verbose.json'
    if matrix_file.exists() and matrix_file.stat().st_size>1024*1024:
        archive.parent.mkdir(exist_ok=True)
        if not archive.exists():
            shutil.copy2(matrix_file,archive)
        if c.sha(archive)!=c.sha(matrix_file):
            raise RuntimeError('verbose matrix archive mismatch')
    if archive.exists():
        result['verbose_collector_archive']={'path':str(archive),'sha256':c.sha(archive),
                                             'reason':'Initial collector included nested raw path tables; no PDS/test rerun'}
    c.write(matrix_file,result)
    sd=[]
    for mode in range(3):
        record=c.read(c.EVIDENCE/('SD_NATIVE_R2_MODE%d.json'%mode))
        if record['status']!='PASS_SCOPED_SD_NATIVE':
            raise RuntimeError('SD scoped suite incomplete')
        log=c.OUT/'sd_native_r1/timing_r2'/('mode%d'%mode)/'execute.log'
        if c.sha(log)!=record['log_sha256']:
            raise RuntimeError('SD result log changed')
        marker=next(line for line in log.read_text(errors='replace').splitlines() if re.match(r'CLOSURE_SD_NATIVE_(PREFIX|FAULT)_PASS',line))
        sd.append({'mode':mode,'seconds':record['seconds'],'marker':marker,
                   'firmware_sha256':record['firmware_sha256'],'binary_sha256':record['binary_sha256'],
                   'result_sha256':c.sha(c.EVIDENCE/('SD_NATIVE_R2_MODE%d.json'%mode)),
                   'log':str(log),'log_sha256':record['log_sha256']})
    c.write(c.EVIDENCE/'SD_NATIVE_SUITE.json',{'status':'PASS_REAL_CPU_FREERTOS_FATFS_SD_FRAGMENT_NATIVE_OP0_OP1_WITH_TWO_NEGATIVES',
        'logical_bytes':1536,'sd_data_bytes':1024,'explicit_zero_bytes':512,'tests':sd,
        'scope':'Fragmented FAT16 cluster4->6, actual SD controller/pins/shared DMA/AXI DDR model, CPU uncached CRC; other weights/Bias/raw Camera SIM_ONLY. Not same-run full SD model Graph74 or BOARD.',
        'first_host_timing_failure_preserved':'SD_NATIVE_MODE0.json',
        'fix':'Host evaluates exact delayed card events instead of skipping #3ns. CPU125/NPU50, RTL, firmware and numeric/transaction oracles unchanged.'})
    print(result['status'],'SD_SUITE_PASS')


if __name__=='__main__':main()
