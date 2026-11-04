"""Build the frozen software using the original compiler recipe and local dependencies."""
import argparse
import importlib.util
import json
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--toolchain', type=Path, required=True)
    parser.add_argument('--label', default='build_repro')
    args = parser.parse_args()
    assert args.label.startswith('build_') and args.label.replace('_', '').isalnum()
    toolchain = args.toolchain.resolve()
    assert (toolchain / 'riscv-none-elf-gcc.exe').is_file()
    software = ROOT / 'software/freertos'
    staged = software / (args.label + '_inputs')
    shutil.copytree(software / 'source', staged)
    original = ROOT / 'evidence/software/original/build_freertos.py'
    spec = importlib.util.spec_from_file_location('frozen_r15_builder', original)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.ROOT, module.SOURCE = software, staged
    module.PROJECT, module.DEMO = ROOT, software / 'source'
    module.FATFS = ROOT / 'software/vendor/fatfs_cn'
    module.KERNEL = ROOT / 'software/vendor/FreeRTOS-Kernel'
    module.TOOLS = toolchain
    # Keep the qualified glyph table; never rewrite the frozen source tree.
    expected = json.loads((ROOT / 'evidence/software/original/FIRMWARE_RESULT.json').read_text())
    module.refresh_font = lambda: expected['glyph_count']
    sys.argv = [str(original), '--label', args.label]
    module.main()
    print('Output: ' + str(software / args.label))


if __name__ == '__main__':
    main()
