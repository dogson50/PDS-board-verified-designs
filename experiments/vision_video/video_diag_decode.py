"""Decode saved diagnostic UART text only; never opens a serial port."""
import argparse
import hashlib
import json
from pathlib import Path
import re

COMMON=['ticks','first_fault_tick','first_fault_mask']
SCHEMA={
 0x900:COMMON+['rx_byte_cycles','rx_packets','rx_error_cycles','staged_bad_packets',
              'recovered_fcs_bad','staged_fcs_bad','staged_malformed','slot_storage_drops'],
 0xa00:COMMON+['frame_start','frame_bad','frame_done','admitted_pixels','fifo_overflow_cycles','abort_requests',
              'post_fcs_good','post_fcs_bad','post_malformed','mac_filtered','mac_storage_drops','gated_fcs_bad',
              'gated_malformed','parser_packets','parser_pixels','header_rejects','active_frame_id','admission_state',
              'w0_input_state','slot_filtered','slot_state','phy_status','phy_delays'],
 0xb00:COMMON+['clean_commit','failed_commit','abort_ack','w0_native_beats','w0_axi_aw','w0_axi_b','w0_axi_b_errors',
              'w0_descriptors','all_axi_b_errors','w0_state','w0_address','w0_flags_bank'],
 0xc00:COMMON+['r0_take','r0_first_take','r0_request_cycles','r0_backpressure_cycles','r0_sequence','r0_flags'],
}
COUNTERS={0x900:set(range(3,11)),0xa00:set(range(3,19))|{22},0xb00:set(range(3,12)),0xc00:set(range(3,7))}
HEADER=re.compile(r'^VDG SNAP=([0-9a-f]{8}) STATUS=([0-9a-f]{8}) GEN=([0-9a-f]{8}) ACK=([0-9a-f]{8}) TIMEOUT=([0-9a-f]{8})$',re.I)
WORD=re.compile(r'^VDG ADDR=([0-9a-f]{8}) DATA=([0-9a-f]{8})$',re.I)

def parse(text):
    result={};current=None
    required={base+4*i for base,names in SCHEMA.items() for i in range(len(names))}
    for line in text.splitlines():
        h=HEADER.fullmatch(line)
        if h:
            if current is not None:raise ValueError('unterminated snapshot')
            index,status,gen,ack,timeout=[int(v,16) for v in h.groups()]
            if index in result or status!=2 or ack!=15 or timeout:raise ValueError('invalid or repeated snapshot header')
            current={'index':index,'generation':gen,'words':{}}
        elif WORD.fullmatch(line):
            if current is None:raise ValueError('word without header')
            addr,data=[int(v,16) for v in WORD.fullmatch(line).groups()]
            if addr not in required or addr in current['words']:raise ValueError('unknown or duplicate register')
            current['words'][addr]=data
        elif line=='VDG_END':
            if current is None or set(current['words'])!=required:raise ValueError('truncated snapshot')
            result[current['index']]=current;current=None
        elif line.startswith('VDG SNAP=') or line.startswith('VDG ADDR='):
            raise ValueError('malformed diagnostic line')
    if current is not None or not result:raise ValueError('missing completed snapshots')
    return result

def compare(before,after,pixels=921600,allow_saturated_r0=False):
    if after['generation']<=before['generation']:raise ValueError('snapshot generation did not advance')
    delta={};lower_bounds={}
    for base,indices in COUNTERS.items():
        for i in sorted(indices):
            a,b=before['words'][base+4*i],after['words'][base+4*i]
            key=f'{base:03x}.{SCHEMA[base][i]}'
            saturated=b==0xffffffff
            if b<a or (saturated and not (allow_saturated_r0 and base==0xc00 and i in [3,5,6])):
                raise ValueError('counter reset/wrap/saturation; cannot infer delta')
            delta[key]=b-a
            if saturated:lower_bounds[key]=b-a
    d=lambda bank,name:delta[f'{bank:03x}.{name}']
    input_clean=(d(0xa00,'frame_done')==1 and d(0xa00,'admitted_pixels')==pixels and
           d(0xb00,'clean_commit')==1 and d(0xb00,'w0_native_beats')==pixels//8 and
           d(0xb00,'w0_axi_aw')==pixels//128 and d(0xb00,'w0_axi_b')==pixels//128)
    clean=(input_clean and
           d(0xc00,'r0_take')>=pixels and d(0xc00,'r0_first_take')>=1)
    fault_names=['900.rx_error_cycles','900.staged_bad_packets','900.recovered_fcs_bad',
      '900.staged_fcs_bad','900.staged_malformed','900.slot_storage_drops',
      'a00.frame_bad','a00.fifo_overflow_cycles','a00.abort_requests','a00.post_fcs_bad',
      'a00.post_malformed','a00.mac_filtered','a00.mac_storage_drops','a00.gated_fcs_bad',
      'a00.gated_malformed','a00.header_rejects','a00.slot_filtered',
      'b00.failed_commit','b00.w0_axi_b_errors','b00.all_axi_b_errors']
    faults={k:delta[k] for k in fault_names if delta[k]}
    result={'before':before['index'],'after':after['index'],'counter_delta':delta,
            'fault_deltas':faults,'complete_counter_chain':clean and not faults,
            'qualification':'COUNTERS_ONLY_NOT_VISUAL_OR_BOARD_PASS; domain ticks are not globally ordered'}
    if allow_saturated_r0:
        result.update(complete_input_chain=input_clean and not faults,saturated_counter_lower_bounds=lower_bounds)
    return result

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('log',type=Path);parser.add_argument('--before',type=int,required=True)
    parser.add_argument('--after',type=int,required=True);parser.add_argument('--pixels',type=int,default=921600)
    args=parser.parse_args();records=parse(args.log.read_text(encoding='ascii'))
    row=compare(records[args.before],records[args.after],args.pixels)
    row['input_sha256']=hashlib.sha256(args.log.read_bytes()).hexdigest()
    print(json.dumps(row,indent=2))

if __name__=='__main__':main()
