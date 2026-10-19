"""Prepare an isolated D750 PDS run from the frozen release; never edit release files."""
from pathlib import Path
import argparse, hashlib, json, re, zipfile

RELEASE = Path(__file__).resolve().parents[3] / 'designs/v0.4.0-d750-d715-cpu170'

def sha(data):
    return hashlib.sha256(data).hexdigest()

def prepare(dst, seed):
    dst = dst.resolve()
    dst.mkdir(parents=True, exist_ok=False)
    archive = RELEASE / 'archives/frozen_source.zip'
    with zipfile.ZipFile(archive) as z:
        for name in z.namelist():
            target = (dst / name).resolve()
            # pathlib.Path.is_relative_to is unavailable on the Python 3.8
            # runner used by the local PDS environment.
            try:
                target.relative_to(dst)
            except ValueError:
                raise AssertionError(name)
        z.extractall(dst)
    # Use the frozen run script, and retain all original placement/route settings.
    script = (dst / 'run_full.tcl').read_text(encoding='utf-8')
    script = re.sub(r'create_project\s+\{[^}]+\}',
                    'create_project {' + dst.as_posix() + '/D750.pds}', script, count=1)
    script = re.sub(r'E:/[^\s"{}]*?/D715_D635_CPU170_BUS170_NPU0_CONTROL',
                    dst.as_posix(), script)
    script, count = re.subn(r'(gplace_seed\s+\{?)\d+', lambda m: m[1] + str(seed), script)
    assert count == 3, count
    assert 'E:/' not in script
    for name in re.findall(r'add_(?:design|constraint)\s+"([^"]+)"', script):
        assert Path(name).is_file(), name
    # D750 differs from D715 in the route-optimize hold targets; exported run_full
    # omits these custom action options, so restore them explicitly BEFORE launch.
    marker = 'launch_tasks [get_tasks {syn_1}] -to_action compile'
    hold = ('set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 '
            'fix_hold_violation_threshold_for_clk_tree 50} '
            '[get_actions route_optimize -of_objects [get_tasks pnr_1]]\n')
    assert script.count(marker) == 1
    script = script.replace(marker, hold + marker)
    top = dst / 'snapshot/source/colorbar2hdmi_ddr_test.sv'
    original = top.read_bytes()
    old = b'E:/vivado_fpga_projects/cpu_d2el_research/soc/D005_BOARD/snapshot/source/soc/boot_image.memh'
    boot = dst / 'snapshot/source/soc/boot_image.memh'
    assert boot.is_file() and original.count(old) == 1
    changed = original.replace(old, boot.as_posix().encode())
    top.write_bytes(changed)
    script += '\nsave_project\nexit\n'
    (dst / 'reproduce.tcl').write_text(script, encoding='utf-8')
    manifest = dict(seed=seed, threads=16, hold_cross_srb_ps=100, hold_clock_tree_ps=50,
                    frozen_archive_sha256=sha(archive.read_bytes()),
                    top_original_sha256=sha(original), top_relocated_sha256=sha(changed),
                    boot_sha256=sha(boot.read_bytes()), tcl_sha256=sha(script.encode()),
                    modification='Only BOOT_INIT_FILE absolute pathname relocated in RTL; content unchanged',
                    input_files={p.relative_to(dst).as_posix():sha(p.read_bytes())
                        for p in dst.rglob('*') if p.is_file()})
    (dst / 'INPUTS.json').write_text(json.dumps(manifest, indent=2), encoding='utf-8')
    print(json.dumps({k:v for k,v in manifest.items() if k!='input_files'}, indent=2))

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--seed', type=int, default=5)
    args = parser.parse_args()
    prepare(args.output, args.seed)
