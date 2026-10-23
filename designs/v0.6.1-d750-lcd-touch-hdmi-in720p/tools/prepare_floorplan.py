"""Create a small, source-named physical floorplan from measured references."""
from pathlib import Path
import hashlib, json, re
from physical_constraints import placements

R = Path(__file__).resolve().parents[1]
P = R / 'project'
E = R / 'evidence/physical_reference'
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
out = R / 'evidence/floorplan_r1'
out.mkdir(exist_ok=False)
pcf = P / 'prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test.pcf'
(out / 'unconstrained_map.pcf').write_bytes(pcf.read_bytes())
(out / 'unconstrained_project.pds').write_bytes((P / 'D750_LCD_TOUCH.pds').read_bytes())
reference = placements(E / 'parent_placement.pcf')
anchors = [line for line in (E / 'parent_groups.fdc').read_text().splitlines()
           if line.startswith('define_attribute {i:u_ddr3_ip/u_ddrphy_top/')]
for bit in (0, 1):
    name = f'u_ddr3_ip/u_ddrphy_top/ddrphy_dfi/phy_wrdata_en_d[{bit}]'
    loc = reference[name + '/opit_0_inv_L6Q']
    anchors.append(f'define_attribute {{i:{name}}} {{PAP_LOC}} {{{loc[0]}:{loc[1]}}}')
assert len(anchors) == 15
fdc = P / 'stable_floorplan.fdc'
assert not fdc.exists()
lines = [
    '# Measured physical floorplan r1. No clock or timing exception changes.',
    '# DDR bounds/15 anchors: timing-passed D750 parent. CPU/IRQ/timer:',
    '# integrated seed3 measured placement with added space for SoC changes.',
    'define_global_attribute {PAP_REGION} {xs_ddr_static(123,239,78,207)[CLMA,CLMS];xs_cpu_local(43,151,79,163)[CLMA,CLMS];xs_irq_local(115,133,149,160)[CLMA,CLMS];xs_timer_local(112,131,154,172)[CLMA,CLMS];xs_lcd_local(112,138,149,174)[CLMA,CLMS];}',
    'define_attribute {u_ddr3_ip/u_ddrphy_top} {PAP_REGION} {xs_ddr_static}',
    'define_attribute {u_cpu_ddr_storage/u_cpu} {PAP_REGION} {xs_cpu_local}',
    'define_attribute {u_cpu_ddr_storage/u_irq_controller} {PAP_REGION} {xs_irq_local}',
    'define_attribute {u_cpu_ddr_storage/u_touch_irq} {PAP_REGION} {xs_irq_local}',
    'define_attribute {u_cpu_ddr_storage/u_peripherals/u_machine_timer} {PAP_REGION} {xs_timer_local}',
]
for region in ('xs_cpu_local', 'xs_irq_local', 'xs_timer_local', 'xs_lcd_local'):
    lines.append(f'define_attribute {{{region}}} {{PAP_SOFT_REGION}} {{TRUE}}')
controls = ['lcd_blk_r', 'lcd_res_r', 'lcd_cs_r', 'lcd_dc_r', 'lcd_wr_r', 'lcd_rd_r',
            'lcd_cres_r', 'lcd_cint_r', 'lcd_cint_oe_r', 'lcd_cscl_r', 'lcd_csda_r']
controls += [f'lcd_d_r[{i}]' for i in range(8)] + [f'touch_irq_ctrl_r[{i}]' for i in range(3)]
for name in controls:
    lines.append(f'define_attribute {{i:u_cpu_ddr_storage/u_peripherals/{name}}} {{PAP_REGION}} {{xs_lcd_local}}')
lines += ['# Native RTL group/FF anchor names survive local LUT permutations.'] + anchors
fdc.write_text('\n'.join(lines) + '\n')
flow = P / 'map_floorplan_r1.tcl'
flow.write_text(f'''open_project {{{(P / 'D750_LCD_TOUCH.pds').as_posix()}}}
set_option max_threads 8
add_constraint {{{fdc.as_posix()}}}
dev_map -force_to_run -input_db_file {{{(P / 'prj_tasks/syn_1/synthesize/colorbar2hdmi_ddr_test_syn.adf').as_posix()}}} -override_pcf TRUE
save_project
puts D750_LCD_FLOORPLAN_MAP_DONE
puts D750_LCD_INSPECT_DONE
exit
''')
record = dict(status='PREPARED_NOT_QUALIFIED', max_threads=8, seed=3, rtl_unchanged=True,
              frequency_hz=170000000, route_mode='normal', fixed_route_claimed=False,
              source_named_ddr_anchors=anchors,
              files={p.relative_to(R).as_posix(): sha(p) for p in (fdc, flow, pcf,
                     P / 'prj_tasks/syn_1/synthesize/colorbar2hdmi_ddr_test_syn.adf')},
              reference_databases={str(p.relative_to(R)): sha(p) for p in (
                  E / 'parent/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf',
                  E / 'integrated_seed3/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf')})
(out / 'PLAN.json').write_text(json.dumps(record, indent=2))
print('Prepared DDR bounds/15 source anchors and four soft regions; mapping validation required.')
