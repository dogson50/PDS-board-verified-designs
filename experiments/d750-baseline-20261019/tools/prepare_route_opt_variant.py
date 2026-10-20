"""Prepare an isolated route-optimize-only PDS experiment.

The input is a completed routed candidate with the same real PLL and timing
constraints.  Only the saved routed database is copied; the source RTL,
mapping and constraints are unchanged.  The generated Tcl reruns
``route_optimize`` with explicit hold-fix settings and then emits a complete
multi-corner timing report.
"""
from __future__ import annotations

from pathlib import Path
import argparse
import hashlib
import json
import shutil


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def copy_tree(src: Path, dst: Path) -> None:
    if dst.exists():
        raise FileExistsError(dst)
    dst.mkdir(parents=True)
    shutil.copy2(src / "D750.pds", dst / "D750.pds")
    for rel in ("prj_tasks/syn_1", "prj_tasks/pnr_1/device_map", "prj_tasks/pnr_1/place_route"):
        shutil.copytree(src / rel, dst / rel)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", type=Path, required=True)
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--hold-cross-srb-ps", type=int, default=100)
    ap.add_argument("--hold-clock-tree-ps", type=int, default=50)
    ap.add_argument("--no-fix-hold", dest="fix_hold", action="store_false", default=True)
    args = ap.parse_args()

    base = args.base.resolve()
    dst = args.output.resolve()
    route = dst / "prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_route.adf"
    copy_tree(base, dst)
    if not route.is_file():
        raise FileNotFoundError(route)

    fix = "TRUE" if args.fix_hold else "FALSE"
    tcl = f"""open_project {{{dst.as_posix()}/D750.pds}}
set_option max_threads 16
route_optimize -force_to_run -input_db_file {{{route.as_posix()}}} -fix_hold_violation_in_route {fix} -fix_hold_violation_threshold_for_clock_path_cross_srb {args.hold_cross_srb_ps} -fix_hold_violation_threshold_for_clk_tree {args.hold_clock_tree_ps}
report_timing -force_to_run -max_path 100 -nworst 1 -report_max_skew -report_exception TRUE
save_project
exit
"""
    (dst / "route_opt.tcl").write_text(tcl, encoding="utf-8")
    inp = {
        "base": str(base),
        "scope": "independent route_optimize and full multi-corner STA; no RTL, mapping or constraint change",
        "hold_cross_srb_ps": args.hold_cross_srb_ps,
        "hold_clock_tree_ps": args.hold_clock_tree_ps,
        "fix_hold_violation_in_route": args.fix_hold,
        "routed_input_sha256": sha(route),
        "project_sha256": sha(dst / "D750.pds"),
        "tcl_sha256": sha(dst / "route_opt.tcl"),
    }
    (dst / "INPUTS.json").write_text(json.dumps(inp, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(inp, indent=2))


if __name__ == "__main__":
    main()
