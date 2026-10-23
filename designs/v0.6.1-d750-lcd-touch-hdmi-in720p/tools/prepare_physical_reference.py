"""Copy immutable routed references for read-only PDS placement export."""
from pathlib import Path
import hashlib, json, zipfile

R = Path(__file__).resolve().parents[1]
out = R / 'evidence/physical_reference'
out.mkdir(exist_ok=True)
sources = (
    ('parent', R.parent / 'd750_upstream/designs/v0.4.0-d750-d715-cpu170/archives/frozen_project.zip',
     'D715_D635_CPU170_BUS170_NPU0_CONTROL.pds'),
    ('integrated_seed3', R / 'evidence/pds_route_20261019_185812/physical_checkpoint.zip',
     'D750_LCD_TOUCH.pds'),
)
manifest = {}
commands = [f'open_project {{{(R / "project/D750_LCD_TOUCH.pds").as_posix()}}}',
            'set_option max_threads 8']
for label, source, project_name in sources:
    target = out / label
    target.mkdir(exist_ok=True)
    with zipfile.ZipFile(source) as z:
        for name in z.namelist():
            if name == project_name or (name.startswith('prj_tasks/') and name.endswith(('.adf', '.pcf'))):
                p = target / name
                p.parent.mkdir(parents=True, exist_ok=True)
                data = z.read(name)
                if p.exists() and p.suffix == '.pds':
                    # PDS saves shell options/state even on a read-only export.
                    # Keep that shell as evidence; immutable .adf files must match.
                    if p.read_bytes() != data:
                        previous = p.with_suffix('.previous.pds')
                        if not previous.exists():
                            previous.write_bytes(p.read_bytes())
                    p.write_bytes(data)
                elif p.exists():
                    assert p.read_bytes() == data, ('Reference copy changed', p)
                else:
                    p.write_bytes(data)
    manifest[label] = dict(source=str(source), source_sha256=hashlib.sha256(source.read_bytes()).hexdigest(),
        files={f.relative_to(target).as_posix(): hashlib.sha256(f.read_bytes()).hexdigest()
               for f in target.rglob('*') if f.is_file()})
    db_options = ' '.join(f'-{option} {{{(target / "prj_tasks" / relative).as_posix()}}}'
        for option, relative in (
            ('db', 'pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf'),
            ('compile_db', 'syn_1/compile/colorbar2hdmi_ddr_test_comp.adf'),
            ('synthesize_db', 'syn_1/synthesize/colorbar2hdmi_ddr_test_syn.adf'),
            ('devmap_db', 'pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf'),
            ('pcf', 'pnr_1/device_map/colorbar2hdmi_ddr_test.pcf'))
        if (target / 'prj_tasks' / relative).exists())
    commands += [f'generate_constraint -file {{{(out / (label + "_placement.pcf")).as_posix()}}} {db_options}',
                 f'generate_constraint -file {{{(out / (label + "_groups.fdc")).as_posix()}}} {db_options} -group -detail -logic',
                 f'generate_constraint -file {{{(out / (label + "_ddr_region.fdc")).as_posix()}}} {db_options} -module_inst {{u_ddr3_ip/u_ddrphy_top}} -region',
                 f'generate_constraint -file {{{(out / (label + "_ddr_fixed_route.fdc")).as_posix()}}} {db_options} -module_inst {{u_ddr3_ip/u_ddrphy_top}} -type fixed_route',
                 f'puts D750_LCD_{label}_PLACEMENT_EXPORTED']
commands += ['puts D750_LCD_INSPECT_DONE', 'exit']
(out / 'INPUTS.json').write_text(json.dumps(manifest, indent=2))
(R / 'project/export_physical_reference.tcl').write_text('\n'.join(commands) + '\n')
print('Prepared isolated copies; no source project or routed input modified.')
