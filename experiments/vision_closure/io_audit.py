"""Account for every missing IO delay; classification is not a timing waiver."""
from collections import Counter
import re

import run as c


def classify(port):
    if port.startswith('mem_'):
        return 'DDR_PHY', 'VENDOR_SERDES_AND_CALIBRATION_EXTERNAL_CONTRACT_REVIEW_REQUIRED'
    if port in ['phy0_txc', 'phy0_txctrl'] or port.startswith('phy0_txd'):
        return 'RGMII_TX', 'BLOCKING_REAL_DDR_OUTPUT_NO_TX_PAD_DELAY_CONTRACT'
    if port in ['phy0_mdc', 'phy0_mdio']:
        return 'MDIO', 'SERIAL_PROTOCOL_BOUND_REQUIRES_ROUTE_AND_PHY_REVIEW'
    if port.startswith('lcd_') or port.startswith('touch_'):
        return 'LCD_TOUCH', 'SOFTWARE_PULSE_AND_ASYNC_INPUT_PROTOCOL_REVIEW_REQUIRED'
    if port in ['hd_scl', 'hd_sda']:
        return 'HDMI_I2C', 'OPEN_DRAIN_SERIAL_PROTOCOL_REVIEW_REQUIRED'
    if port.startswith('sddat'):
        return 'SD_READ_ONLY', 'INPUT_DELAY_EXISTS_OUTPUT_ENABLE_CONSTANT_REQUIRES_MAPPED_AUDIT'
    if port.startswith('uart_'):
        return 'UART', 'ASYNC_TWO_STAGE_RX_AND_BIT_PERIOD_TX_BOUND_REVIEW_REQUIRED'
    if port.startswith('led['):
        return 'STATUS_LED', 'NON_SAMPLED_STATUS_OUTPUT_NO_EXTERNAL_SETUP_HOLD'
    if port == 'clk_n':
        return 'DIFFERENTIAL_CLOCK', 'CLOCK_PORT_NOT_DATA_INPUT_DDR_REF_IP_CONFIGURATION'
    if port in ['rst_in', 'rstn_out']:
        return 'RESET', 'ASYNC_ASSERT_SYNC_RELEASE_AND_EXTERNAL_RESET_TIMING_REVIEW'
    raise RuntimeError('unclassified IO port: ' + port)


def main():
    log = c.OUT / 'resta_r3/timing_cdc.log'
    text = log.read_text(errors='replace')
    observed = sorted(set(re.findall(r"Timing-(408[67]): Port '([^']+)' is not constrained", text)))
    counts = Counter(code for code, port in observed)
    if counts != {'4086': 47, '4087': 112}:
        raise RuntimeError('original IO completeness mismatch: ' + str(counts))
    rows = [{'direction': 'input' if code == '4086' else 'output', 'port': port,
             'family': classify(port)[0], 'status': classify(port)[1]} for code, port in observed]
    original = c.read(c.REPO / 'evidence/C10_VISION_NATIVE_20261030/SOC_SYNTHESIS.json')
    required = ['colorbar2hdmi_ddr_test_125.sv', 'pgl_rgmii_r0_mirror_tx.v', 'rtl8211f_mdio_init.v',
                'mdio_clause22_master.v', 'uart_rx_phy.v', 'soc_touch_irq.v', 'main150_npu_d_strict.fdc']
    source = {row['path']: row['sha256'] for row in original['inputs'] if row['path'].split('/')[-1] in required}
    result = {'status': 'COMPLETE_CLASSIFICATION_NOT_IO_SIGNOFF', 'source_log': str(log), 'log_sha256': c.sha(log),
        'counts': dict(counts), 'family_counts': dict(Counter(row['family'] for row in rows)), 'ports': rows,
        'source_sha256': source, 'rgmii_tx_evidence': {
            'actual_rtl': 'pgl_rgmii_r0_mirror_tx GTP_ODDR_E1 TXD/CTRL/TXC, ref_clk125, live R0 mirror packets',
            'phy_init': 'rtl8211f_mdio_init sets and reads back TX delay bit8; RX delay separately controlled',
            'missing': 'No generated TX pad clock/output delay in active strict FDC. Need PHY TX-ID min/max and board clock/data skew; cannot copy RX budget or treat outputs as static.'},
        'waivers_added': [], 'bitstream_signoff': 'BLOCKED_PENDING_PROTOCOL_AND_REAL_EXTERNAL_TIMING_REVIEW'}
    c.write(c.EVIDENCE / 'IO_AUDIT.json', result)
    print(result['status'], result['family_counts'])


if __name__ == '__main__':
    main()
