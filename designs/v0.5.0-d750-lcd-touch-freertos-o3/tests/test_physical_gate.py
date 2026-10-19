"""Release-gate tests use synthetic files; these are not FPGA qualification."""
from pathlib import Path
import importlib.util
import json
import os
import tempfile
import time
import unittest

spec = importlib.util.spec_from_file_location('physical_gate', Path(__file__).resolve().parents[1] / 'tools/physical_gate.py')
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class PhysicalGateTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.previous_root = gate.R
        gate.R = self.root
        self.route = self.root / 'evidence/route'
        self.route.mkdir(parents=True)
        self.config = dict(revision='fixture', constraint_file='project/physical.fdc',
                           route_flow='project/route.tcl', map_check='evidence/map.json',
                           placed_check='evidence/placed.json', plan='evidence/plan.json', source_anchors=15,
                           parameters=dict(seed=3, max_threads=8, place_mode='normal', route_mode='normal',
                                           hold_cross_srb_ps=100, hold_clock_tree_ps=50, cpu_nominal_hz=170000000))
        self.write('evidence/ACTIVE_FLOORPLAN.json', self.config)
        self.write('project/physical.fdc', 'constraint fixture')
        self.write('project/route.tcl', 'flow fixture')
        self.write('evidence/plan.json', {})
        self.write('evidence/route/PROCESS.json', dict(flow=str(self.root / self.config['route_flow']),
                                                    flow_sha256=gate.sha(self.root / self.config['route_flow'])))
        self.write('evidence/route/stdout.log', 'FLOORPLAN_MAP_PASS\nFLOORPLAN_PLACED_PASS\n')
        dbs = {}
        for name, path in (
            ('synthesis', 'project/prj_tasks/syn_1/synthesize/colorbar2hdmi_ddr_test_syn.adf'),
            ('mapped', 'project/prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf'),
            ('routed', 'project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf'),
        ):
            self.write(path, name + ' db fixture')
            dbs[name + '_database_sha256'] = gate.sha(self.root / path)
        for mode, path in (('map', 'evidence/map.json'), ('placed', 'evidence/placed.json')):
            pcf = self.write('evidence/' + mode + '.pcf', mode + ' pcf fixture')
            data = dict(status='PASS', mode=mode, pcf=str(pcf), pcf_sha256=gate.sha(pcf),
                        floorplan_sha256=gate.sha(self.root / self.config['constraint_file']),
                        anchors_applied=15, anchors=[dict(matched=['fixture']) for _ in range(15)], **dbs)
            data.update(region_assignments=dict(xs_ddr_static=500, xs_cpu_local=1000, xs_irq_local=10,
                                                xs_timer_local=20, xs_lcd_local=10),
                        actual_ddr_bounds=[123, 239, 78, 207], fixed_route_verified=False)
            self.write(path, data)
            os.utime(self.root / path, (time.time() + 1, time.time() + 1))
        self.write('evidence/PHYSICAL_EXTRA_INPUTS_SHA256.json', {
            name: gate.sha(self.root / name) for name in (
                'evidence/ACTIVE_FLOORPLAN.json', self.config['constraint_file'], self.config['route_flow'])})

    def tearDown(self):
        gate.R = self.previous_root
        self.tmp.cleanup()

    def write(self, name, data):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(data) if isinstance(data, dict) else data)
        return path

    def test_matching_evidence_passes(self):
        self.assertEqual(gate.verify_physical(self.route)['status'], 'PASS')

    def test_changed_constraint_rejected(self):
        self.write(self.config['constraint_file'], 'changed')
        with self.assertRaisesRegex(AssertionError, 'Physical input drift'):
            gate.verify_physical(self.route)

    def test_other_routed_database_rejected(self):
        self.write('project/prj_tasks/pnr_1/place_route/colorbar2hdmi_ddr_test_pnr.adf', 'different database')
        with self.assertRaisesRegex(AssertionError, 'Database drift'):
            gate.verify_physical(self.route)

    def test_changed_placement_rejected(self):
        self.write('evidence/placed.pcf', 'different placement')
        with self.assertRaisesRegex(AssertionError, 'Physical PCF drift'):
            gate.verify_physical(self.route)

    def test_old_check_rejected(self):
        os.utime(self.root / self.config['map_check'], (1, 1))
        with self.assertRaisesRegex(AssertionError, 'Stale physical check'):
            gate.verify_physical(self.route)

    def test_wrong_flow_rejected(self):
        process = json.loads((self.route / 'PROCESS.json').read_text())
        process['flow'] = str(self.root / 'another_flow.tcl')
        self.write('evidence/route/PROCESS.json', process)
        with self.assertRaisesRegex(AssertionError, 'Different physical flow'):
            gate.verify_physical(self.route)


if __name__ == '__main__':
    unittest.main()
