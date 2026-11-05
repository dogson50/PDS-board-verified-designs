# 分支用途

整理日期：2026-11-05。登记现有 9 个远端分支，保留各自历史与工程。

[首页](../../README.md) · [全部版本](../../VERSIONS.md) · [维护规则](POLICY.md)

| 分支 | 用途 | 登记提交 |
| --- | --- | --- |
| `main` | 版本导航和原有历史归档；最新工程通过版本链接进入 | [`5f7975fd9ab7`](https://github.com/dogson50/PDS-board-verified-designs/tree/5f7975fd9ab700bcb52627cb231813386a6dfd10) |
| `release/r15-cpu125-npu100-hdmi-detection-20261104` | 当前完整系统；源码、bit和CPU程序同版配套 | [`696b1f236b8f`](https://github.com/dogson50/PDS-board-verified-designs/tree/696b1f236b8fbebb3d1ae5d3a57a60fae255ac50) |
| `release/v0.6.1-d750-lcd-touch-hdmi-in720p` | 无NPU HDMI输入基线 | [`3d4654588150`](https://github.com/dogson50/PDS-board-verified-designs/tree/3d46545881504b1e5278a2486ddeb133a7b6ac87) |
| `d750-release` | CPU170历史基线，已有同提交固定tag | [`89e824e27698`](https://github.com/dogson50/PDS-board-verified-designs/tree/89e824e27698325afe5d637d88cdbc143a571e9d) |
| `hdmi-only-release` | HDMI-only 1080p历史版，已有同提交固定tag | [`4069482b872b`](https://github.com/dogson50/PDS-board-verified-designs/tree/4069482b872b39c9598cdbc0e7ba418782f208b8) |
| `feat/d750-soc125-host-yunet-v1` | V1封存；PC YuNet与NPU计算测试分开 | [`4ba248f84eda`](https://github.com/dogson50/PDS-board-verified-designs/tree/4ba248f84eda5eb36e253f6efbb7a9de60730d91) |
| `feat/d750-l2-fmax` | 独立CPU/L2频率研究历史分支；不继承整机资格 | [`09940a06b369`](https://github.com/dogson50/PDS-board-verified-designs/tree/09940a06b369b19b4dd9daefbb8b5f2a650d4f02) |
| `handoff/r12-cpu125-npu100-app200-20261103` | 跨电脑物理实现交接；非已布线/上板版 | [`362969645a5e`](https://github.com/dogson50/PDS-board-verified-designs/tree/362969645a5ead7ac1d9735b51141965351fffce) |
| `release/c10-contest-demo-r1` | 历史NPU50以太网检测冻结演示；非当前R15 | [`e651e4405a2d`](https://github.com/dogson50/PDS-board-verified-designs/tree/e651e4405a2df56ed95d9cb6961ab5758f1069dc) |

`main` 的登记提交是本轮整理前的起点，此后可继续快进更新导航。其他行固定登记时的版本身份；工程内容与当时的原始说明保留。

## 取用方法

浏览版本总表中的完整目录链接，或克隆对应分支。只下载 `main` 不会自动下载 R15、v0.6.1、R12 和 C10 等独立分支。

已有 tag 也保留原位置。一个分支可能同时包含多个历史目录；一个 tag 固定的是整个仓库快照，不意味着其中每个候选目录都已验收。

本页由 `catalog.json` 生成；分类不删除、不合并、不重命名分支，也不改变原始验证资格。
