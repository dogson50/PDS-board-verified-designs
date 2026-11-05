"""Generate version navigation and check pinned Git paths without running EDA."""
import argparse
from functools import lru_cache
import json
from pathlib import Path
import re
import subprocess
from urllib.parse import quote, unquote, urlparse

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / 'docs/versions/catalog.json'


def git(*args, check=True):
    return subprocess.run(['git', '-C', str(ROOT), *args], capture_output=True,
                          encoding='utf-8', errors='strict', check=check)


@lru_cache(maxsize=None)
def exists(commit, path):
    return git('cat-file', '-e', f'{commit}:{path}', check=False).returncode == 0


def tree_url(data, version):
    return f"{data['repository']}/tree/{version['commit']}/{quote(version['path'])}"


def file_url(data, version, name):
    return f"{data['repository']}/blob/{version['commit']}/{quote(version['path'] + '/' + name)}"


def render(data):
    versions = ['# 版本总表', '', f"整理日期：{data['updated']}。按用途与验证范围选版本；每个工程入口固定到完整提交。", '',
                '[返回首页](README.md) · [分支用途](docs/versions/BRANCHES.md) · [维护规则](docs/versions/POLICY.md)', '',
                '## 推荐版本与基线', '',
                '当前完整系统为 **R15**。CPU基线、无NPU视频基线和完整系统分别选择，不互相借用频率或板测分数。', '']
    headings = [('recommended', None), ('baseline', None), ('history', '历史版本'), ('candidate', '候选与交接版本')]
    for group, heading in headings:
        if heading:
            versions += [f'## {heading}', '']
        for v in data['versions']:
            if v['group'] != group:
                continue
            versions += [f"### {v['name']}", '',
                         f"{v['purpose']}。", '',
                         f"实际配置：{v['clocks']}。", '',
                         f"验证范围：{v['qualification']}。", '',
                         f"[完整目录]({tree_url(data, v)}) · [使用说明]({file_url(data, v, v['readme'])})", '',
                         f"- 原始{('标签' if v['ref_kind'] == 'tag' else '分支')}：`{v['ref']}`",
                         f"- 固定提交：`{v['commit']}`", f"- 目录：`{v['path']}`", '']
            if v['evidence']:
                versions += ['证据：' + ' · '.join(f'[{p}]({file_url(data, v, p)})' for p in v['evidence']), '']
            if v.get('bit_sha256'):
                versions += [f"- bit SHA256：`{v['bit_sha256']}`",
                             f"- 固件 SHA256：`{v['firmware_sha256']}`", '']
    versions += ['## 不要混用的版本', '',
                 '- R15 的 PC 只供视频，模型在 FPGA NPU 执行；V1 的 YuNet 检测和画框在 PC。',
                 '- C10 是 CPU125/NPU50 的以太网演示；R15 是 CPU125/NPU100 的 HDMI 完整系统。',
                 '- R12 是综合/仿真交接，未包含合格布线或可直接上板位流。',
                 '- S30/C09 的 CPU200 属于旧 CPU 工程，不代表 D750/R15 已闭合 CPU200 时序。',
                 '- GitHub Releases 只收录部分历史版本；其旧 Latest 标签不作为当前系统入口。', '',
                 '本页由 `docs/versions/catalog.json` 生成。修改清单后运行 `python tools/repository/catalog.py --write --check`。', '']
    branches = ['# 分支用途', '', f"整理日期：{data['updated']}。登记现有 {len(data['branches'])} 个远端分支，保留各自历史与工程。", '',
                '[首页](../../README.md) · [全部版本](../../VERSIONS.md) · [维护规则](POLICY.md)', '',
                '| 分支 | 用途 | 登记提交 |', '| --- | --- | --- |']
    for b in data['branches']:
        url = f"{data['repository']}/tree/{b['commit']}"
        branches.append(f"| `{b['name']}` | {b['role']} | [`{b['commit'][:12]}`]({url}) |")
    branches += ['', '`main` 的登记提交是本轮整理前的起点，此后可继续快进更新导航。其他行固定登记时的版本身份；工程内容与当时的原始说明保留。', '',
                 '## 取用方法', '',
                 '浏览版本总表中的完整目录链接，或克隆对应分支。只下载 `main` 不会自动下载 R15、v0.6.1、R12 和 C10 等独立分支。', '',
                 '已有 tag 也保留原位置。一个分支可能同时包含多个历史目录；一个 tag 固定的是整个仓库快照，不意味着其中每个候选目录都已验收。', '',
                 '本页由 `catalog.json` 生成；分类不删除、不合并、不重命名分支，也不改变原始验证资格。', '']
    return {ROOT / 'VERSIONS.md': '\n'.join(versions), ROOT / 'docs/versions/BRANCHES.md': '\n'.join(branches)}


def validate(data, generated):
    errors = []
    ids = [v['id'] for v in data['versions']]
    if len(set(ids)) != len(ids) or data['recommended_version'] not in ids:
        errors.append('Duplicate IDs or missing recommended version')
    if [v['id'] for v in data['versions'] if v['group'] == 'recommended'] != [data['recommended_version']]:
        errors.append('Exactly one recommended version is required')
    for v in data['versions']:
        if not re.fullmatch('[0-9a-f]{40}', v['commit']):
            errors.append(f"Invalid commit: {v['id']}")
            continue
        prefix = 'refs/tags/' if v['ref_kind'] == 'tag' else 'refs/remotes/origin/'
        ref = git('rev-parse', '--verify', prefix + v['ref'] + '^{commit}', check=False)
        if ref.returncode or ref.stdout.strip() != v['commit']:
            errors.append(f"Ref mismatch: {v['id']}")
        for path in [v['readme'], *v['evidence'], *v['artifacts']]:
            if not exists(v['commit'], v['path'] + '/' + path):
                errors.append(f"Missing {v['id']}: {path}")
    for branch in data['branches']:
        ref = f"refs/remotes/origin/{branch['name']}"
        actual = git('rev-parse', '--verify', ref + '^{commit}', check=False)
        if actual.returncode:
            errors.append(f"Missing branch: {branch['name']}")
        elif branch['name'] == 'main':
            if git('merge-base', '--is-ancestor', branch['commit'], ref, check=False).returncode:
                errors.append('main no longer descends from its recorded baseline')
        elif actual.stdout.strip() != branch['commit']:
            errors.append(f"Branch moved; update catalog: {branch['name']}")
        if branch['version_id'] is not None and branch['version_id'] not in ids:
            errors.append(f"Unknown version ID: {branch['name']}")
    remote_branches = set(git('for-each-ref', '--format=%(refname:strip=3)', 'refs/remotes/origin/').stdout.splitlines()) - {'HEAD'}
    if remote_branches != {b['name'] for b in data['branches']}:
        errors.append('Remote branch inventory differs from catalog')
    tags = set(git('tag', '--list').stdout.splitlines())
    if tags != {v['ref'] for v in data['versions'] if v['ref_kind'] == 'tag'}:
        errors.append('Tag inventory differs from catalog')
    for path, expected in generated.items():
        if not path.exists() or path.read_text(encoding='utf-8') != expected:
            errors.append(f'Generated document is stale: {path.name}')
    for doc in [ROOT / 'README.md', *generated, ROOT / 'docs/versions/POLICY.md']:
        for target in re.findall(r'\]\(([^)]+)\)', doc.read_text(encoding='utf-8')):
            url = urlparse(target)
            if url.scheme:
                if target.startswith(data['repository'] + '/'):
                    suffix = target[len(data['repository']) + 1:]
                    match = re.fullmatch(r'(tree|blob)/([0-9a-f]{40})(?:/(.+))?', suffix)
                    if not match or (match[3] and not exists(match[2], unquote(match[3]))):
                        errors.append(f'Invalid pinned GitHub link in {doc.name}: {target}')
                continue
            path = (doc.parent / unquote(url.path)).resolve()
            relative = path.relative_to(ROOT).as_posix()
            if not path.exists() and not exists('HEAD', relative):
                errors.append(f'Missing relative link: {doc.name} -> {target}')
    r15 = next(v for v in data['versions'] if v['id'] == 'r15')
    release = json.loads(git('show', f"{r15['commit']}:{r15['path']}/RELEASE.json").stdout)
    if release['bitstream_sha256'] != r15['bit_sha256'] or release['firmware_sha256'] != r15['firmware_sha256']:
        errors.append('R15 artifact identities differ from original release')
    if not release['board_functional_acceptance'] or not release['all_12_native_timing_summaries_pass']:
        errors.append('R15 qualification is not supported by original release')
    if errors:
        raise SystemExit('\n'.join(errors))
    print(f"PASS: {len(data['versions'])} versions, {len(data['branches'])} branches, {len(tags)} tags; paths, document links and R15 identities checked")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write', action='store_true', help='Regenerate VERSIONS.md and BRANCHES.md')
    parser.add_argument('--check', action='store_true', help='Validate inventory, generated docs and pinned links')
    args = parser.parse_args()
    data = json.loads(DATA.read_text(encoding='utf-8'))
    generated = render(data)
    if args.write:
        for path, content in generated.items():
            path.write_text(content, encoding='utf-8', newline='\n')
    if args.check or not args.write:
        validate(data, generated)


if __name__ == '__main__':
    main()
