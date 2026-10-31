"""Bound the isolated eviction fallback against the locked RC tree-PLRU."""
import itertools
import run as c
import release_candidate as rc


def main():
    cpu = rc.OUT / 'source/VexiiRiscv.v'
    wrapper = rc.OUT / 'source/cpu_ddr_storage_subsystem.v'
    text = cpu.read_text(errors='strict')
    prefix = 'LsuL1Plugin_logic_lsu_ctrl_plruLogic_core_'
    expected = [
        'evict_sel_0 = (! ' + prefix + 'evict_logic_0_state);',
        'evict_logic_1_state = ' + prefix + 'io_context_state_1[' + prefix + 'evict_logic_1_stateSel];',
        'evict_sel_1 = (! ' + prefix + 'evict_logic_1_state);',
        'io_update_state_0[0] = ' + prefix + 'io_update_id[1];',
        'io_update_state_1[' + prefix + 'update_logic_1_sel] = ' + prefix + 'io_update_id[0];',
    ]
    if any(prefix + fragment not in text for fragment in expected):
        raise RuntimeError('locked RC replacement equations changed')
    count = 0
    # 0..7 are the eviction buffer tags. 8..11 represent arbitrary unrelated
    # resident tags (including old video). Full valid sets cover the worst
    # capacity case; start with every ordering and every PLRU state.
    for initial in itertools.permutations(range(12), 4):
        for bits in range(8):
            tags = list(initial)
            root, children = bits & 1, [(bits >> 1) & 1, (bits >> 2) & 1]
            for tag in range(8):
                if tag in tags:
                    way = tags.index(tag)
                else:
                    side = 1 - root
                    way = side * 2 + 1 - children[side]
                    tags[way] = tag
                root = way >> 1
                children[root] = way & 1
            if any(tag >= 8 for tag in tags):
                raise RuntimeError('old line can survive: ' + str((initial, bits, tags)))
            count += 1
    proof = {'status': 'PASS_EXHAUSTIVE_RC_REPLACEMENT_MODEL_NOT_NEW_RTL_SIM',
        'cases': count, 'distinct_buffer_tags_per_set': 8, 'source': {
            str(cpu): c.sha(cpu), str(wrapper): c.sha(wrapper)},
        'equations': expected,
        'scope': 'Exact RC tree-PLRU equations, full valid4-way sets, every initial resident-tag order and3-bit policy state. No concurrent cached access or video access during sweep. Actual CPU two-update bytes/transactions checked separately.',
        'cpu_evidence': 'CAMERA_EVICTION_PROBE.json',
        'not_generic_riscv_cache_operation': True, 'not_linked_to_rc': True}
    c.write(rc.EVIDENCE / 'CAMERA_CACHE_POLICY.json', proof)
    print(proof['status'], count, flush=True)


if __name__ == '__main__':
    main()
