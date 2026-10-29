"""Bind the current physical baseline and pack actual C10 inputs, never reference outputs."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import zlib

from run_c10_boot_placement import REPO, TOP, read, sha, write

LAB = Path('A:/PDS-D750-p125-c10-integration-20261028')
BASE = LAB/'experiments/capture_fanout_r1/soc_synth_initialized'
DATA = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps')
EVIDENCE = REPO/'evidence/C10_DEPLOYMENT_20261029'
SW = REPO/'designs/v0.6.0-d750-175-camera-touch-integration/software'


def baseline():
    result = read(BASE/'RESULT.json')
    inputs = result['inputs'] + result['rom_inputs']
    failures = [row['path'] for row in inputs if sha(Path(row['path'])) != row['sha256']]
    if failures:
        raise RuntimeError('frozen synthesis inputs changed: '+str(failures))
    files = [BASE/'capacity_soc.pds', BASE/('prj_tasks/syn_1/synthesize/'+TOP+'_syn.vm'),
             BASE/('prj_tasks/pnr_1/place_route/'+TOP+'_plc.adf')]
    active = read(REPO/'evidence/ACTIVE_PROGRESS.json')
    record = {'status':'PASS_BASELINE_IDENTITIES_NOT_NEW_PHYSICAL_QUALIFICATION',
              'git_head':subprocess.check_output(['git','rev-parse','HEAD'],cwd=REPO,text=True).strip(),
              'physical_reference':str(BASE), 'source_and_rom_inputs':inputs,
              'physical_sha256':{str(p):sha(p) for p in files},
              'clocks_hz':{'cpu':125000000,'npu':50000000},'enable_npu':1,
              'resources':result['resources'],'place':{'worst_percent':297.40,'over100':82,'over200':21,'estimated_wire_length':2499214},
              'route':active['latest_diagnostic_route'],'golden':active['latest_full74'],
              'existing_firmware':active['latest_r17_firmware_build'],
              'board':'NO_C10_BOARD_QUALIFICATION_V1_IS_SEPARATE',
              'pending':['new deployed firmware execution','SD full model transfer','second input actual results',
                         'architecture/placement improvement','Route PASS','multicorner STA CDC IO','bitstream','authorized board acceptance']}
    write(EVIDENCE/'CURRENT_BASELINE.json',record)


def pack(target):
    old = read(REPO/'evidence/c10_ddr_payload_manifest_20261029_fat/FAT_PAYLOAD_MANIFEST.json')
    target.mkdir(parents=True,exist_ok=False)
    (target/'C10').mkdir()
    packed = []
    for row in old['files']:
        # The DDR model poisons both regions before RTL preprocessing. These
        # files are verification references; never feed them to the DUT.
        if row['source'].endswith(('feature.mem','rgb.mem')):
            continue
        source = DATA/row['source']
        if sha(source) != row['source_sha256']:
            raise RuntimeError('model input identity mismatch: '+str(source))
        size = row['bytes']
        data = bytearray(size)
        if source.name == 'connected_model.hex':
            start = int(row['c10_offset'],16)
            seen = set()
            for line in source.read_text().splitlines():
                parts = line.split()
                if not parts: continue
                if len(parts)!=2: raise ValueError('invalid sparse model record')
                address = int(parts[0],16)
                if address in seen or address%16 or not start<=address<=start+size-16:
                    raise ValueError('duplicate, unaligned or out-of-window model record')
                seen.add(address)
                data[address-start:address-start+16] = int(parts[1],16).to_bytes(16,'little')
            populated = len(seen)*16
        else:
            width = 16 if source.name=='feature.mem' else 3
            tokens = source.read_text().split()
            if len(tokens)*width != size: raise ValueError('unexpected input length')
            for i,token in enumerate(tokens):
                data[i*width:(i+1)*width]=int(token,16).to_bytes(width,'little')
            populated = size
        path = target/row['fat_path']
        path.write_bytes(data)
        crc = zlib.crc32(data)&0xffffffff
        if sha(path)!=row['payload_sha256'] or crc!=int(row['payload_crc32'],16):
            raise RuntimeError('packing differs from verified source identity')
        fields={k:v for k,v in row.items() if k not in ('staged_file','lba_start','lba_end_exclusive')}
        packed.append(dict(fields,source=str(source),file=str(path),populated_bytes=populated,
                           initialized_zero_hole_bytes=size-populated))
    record={'status':'PASS_PACKED_BYTES_SHA_CRC_ONLY_NOT_TRANSFER',
            'scope':'DENSE_FILES_REQUIRED_ZERO_HOLES_RETAINED_NO_REFERENCE_OUTPUTS_LOADED',
            'fat_lba_assignment':'NOT_ASSIGNED_BY_FILE_PACKAGER; FatFs resolves actual clusters at runtime',
            'files':packed,'bytes':sum(p['bytes'] for p in packed),
            'reference_files_excluded':['feature.mem','rgb.mem','connected_reference.bin','full_raw_int32.bin','full_quant_reference.bin','pairs.mem'],
            'output_initialization_proof':{'source':'sim/latest_c10/rtl_support/shared_dma_fixture.sv',
                'sha256':sha(DATA.parent/'latest_c10/rtl_support/shared_dma_fixture.sv'),
                'poisoned_output_ranges':['0x00400000..0x00a3ffff','0x00b00000..0x023fffff','0x02400000..0x0252bfff'],
                'full74_evidence':'evidence/C10_DEPLOYMENT_20261029/GOLDEN_SIM_RESULT.json'}}
    write(target/'CRC_MANIFEST.json',record)
    write(EVIDENCE/'PAYLOAD_PACKAGE.json',record)


def contract():
    graph=read(DATA/'workload/connected_graph.json')
    rows=re.findall(r'\{((?:0x[0-9a-fA-F]+u,?)+)\}',(SW/'graph74.h').read_text())
    descriptors=[[int(t[:-1],16) for t in row.split(',')] for row in rows]
    fields=['kind','h','w','src_h','src_w','cin','cout','k','stride','activation','segs','offs',
            'src1','dst','weight','bias','shift','bytes']
    if len(descriptors)!=74 or graph['counts']!={'conv':63,'ops':74}:
        raise RuntimeError('graph count mismatch')
    operations=[]
    for op,descriptor in zip(graph['ops'],descriptors):
        expected=[op[f] for f in fields]+op['src']
        if descriptor!=expected: raise RuntimeError('descriptor mismatch op '+str(op['id']))
        sources=[v for v in op['src'] if v]
        consumers=[n['id'] for n in graph['ops'] if op['dst'] in n['src'] or op['dst']==n['src1']]
        row={'op':op['id'],'name':op['name'],'kind':op['kind'],'m':op['h']*op['w'],
             'n':op['cout'],'k':op['cin']*op['k']*op['k'],
             'products':op['h']*op['w']*op['cout']*op['cin']*op['k']*op['k'] if op['kind']==1 else 0,
             'source_offsets':sources,'destination':op['dst'],'bytes':op['bytes'],
             'cpu_destination':0x90000000+op['dst'],'ddr_local_destination':0x10000000+op['dst'],
             'producer':op['id'],'consumers':consumers,
             'last_graph_consumer':max(consumers,default=op['id']),
             'source_file':'PRODUCED_BY_RTL_NOT_REFERENCE_PRELOAD',
             'cache':'UNCACHED_ALIAS_OUTSIDE_0x98000000_0x9bffffff'}
        if op['kind']==1:
            row['weight_layout']={'base':op['weight'],'oc16_stride':0x20000,'ic16_stride':4096,
                                  'bytes_per_block':op['k']*op['k']*16*16,
                                  'prefix_op0_special_contiguous_bytes':432 if op['id']==0 else None}
            row['bias']={'base':op['bias'],'bytes':op['cout']*4,'format':'signed_INT32_folded_rounding'}
            row['parameter_source']='workload/connected_model.hex; dense zero holes initialized'
        operations.append(row)
    record={'status':'PASS_ALL_74_DESCRIPTOR_WORDS_MATCH_UPSTREAM_GRAPH',
            'input_sha256':{str(p):sha(p) for p in [SW/'graph74.h',DATA/'workload/connected_graph.json',DATA/'ingress/IDENTITY.json']},
            'model':{k:graph[k] for k in ['model','ultralytics','model_sha256','input_sha256','input_contract','quantization','memory']},
            'ops':operations,'total_mac_products':sum(o['products'] for o in operations),
            'post_output_contract':'x1,y1,x2,y2,packed_class_score,anchor; max64 records',
            'hardware_rearm':'ENDPOINT_STARTED_STICKY_UNTIL_NPU_RESET; sequential frames not yet supported',
            'lifecycle_scope':'GRAPH_LEVEL_DDR_LIFETIMES_NOT_ONCHIP_CONTEXT_OR_PREFETCH_PROOF'}
    write(EVIDENCE/'DATA_CONTRACT.json',record)


def archive_deployment():
    root=LAB/'experiments/deployment_r1'
    builds={}
    for name in ['firmware_sd_model_only','firmware_inference']:
        folder=root/name;manifest=read(folder/'C10_FIRMWARE_BUILD_RESULT.json')
        mapping=(folder/'freertos_demo.map').read_text()
        def address(symbol):
            matches=re.findall(r'^\s*(0x[0-9a-f]+)\s+'+symbol+r'(?:\s|$)',mapping,re.M)
            if not matches:raise RuntimeError('missing linked boundary '+symbol)
            return int(matches[-1],16)
        end=address('__image_end');workspace=address('__ddr_bss_end');stack=address('__stack_limit')
        if not 0x84300000<end<=0x84340000 or not 0x84200000<workspace<=stack==0x8420f000:
            raise RuntimeError('firmware memory layout invalid')
        for item in ['elf','app_bin','bundle']:
            if sha(folder/Path(manifest[item]['path']).name)!=manifest[item]['sha256']:raise RuntimeError('image changed')
        builds[name]={'build':manifest,'linked_memory':{'app_image_end':hex(end),'app_limit':'0x84340000','app_free_bytes':0x84340000-end,
                      'private_workspace_end':hex(workspace),'initial_stack_limit':hex(stack),'private_free_before_stack_bytes':stack-workspace,
                      'link_map_sha256':sha(folder/'freertos_demo.map')}}
    for source,name in [(root/'loader_unit_r2/RESULT.json','LOADER_UNIT.json'),(root/'service_unit_r2/RESULT.json','SERVICE_UNIT.json')]:
        shutil_source=source.read_bytes();(EVIDENCE/name).write_bytes(shutil_source)
    write(EVIDENCE/'FIRMWARE_BUILDS.json',{'status':'PASS_BUILD_AND_LINK_SPACE_NOT_BOARD_OR_SD_EXECUTION','builds':builds})
    package=read(EVIDENCE/'PAYLOAD_PACKAGE.json')
    package['fat_lba_assignment']='NOT_ASSIGNED_BY_FILE_PACKAGER; FatFs resolves actual clusters; historical three-file image LBA fields are inapplicable'
    for item in package['files']:
        for key in ['staged_file','lba_start','lba_end_exclusive']:item.pop(key,None)
    write(EVIDENCE/'PAYLOAD_PACKAGE.json',package)


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--package-dir',type=Path)
    ap.add_argument('--archive',action='store_true')
    args=ap.parse_args()
    EVIDENCE.mkdir(exist_ok=True)
    baseline()
    contract()
    if args.package_dir: pack(args.package_dir)
    if args.archive: archive_deployment()
    print('PASS baseline identities and graph74 contract; packaging is not transfer qualification')


if __name__=='__main__': main()
