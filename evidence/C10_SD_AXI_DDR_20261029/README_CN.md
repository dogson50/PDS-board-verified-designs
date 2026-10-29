# SD writer / AXI / DDR 读回验证

实际 FEATURE payload 前2KiB，经生产 SD writer、W2共享DMA、AXI行为DDR和R2 DMA读回；CRC32为`5a19e07e`。正常流程、BRESP注错、DDR篡改检测均通过。测试DDR只用低20bit作稀疏存储索引，另逐笔检查完整AW/AR地址，不能靠别名通过。

这是 **RTL + DDR行为模型 PASS**。输入从有哈希的文件注入writer源端，未经过真实SD控制器、SD卡、DDR PHY或板卡；不等于完整SD→DDR/实板PASS。CPU125/NPU50的r17 Full74结果是独立证据，本测试未执行NPU。

Ubuntu-A内复现（输出目录必须不存在）：

```sh
python3 /mnt/a/PDS-D750-175-camera-touch/tools/run_sd_dma_axi_ddr.py \
  --out /mnt/a/PDS-D750-p125-c10-integration-20261028/experiments/sd_axi_ddr_reproduce
```

`RESULT.json`记录工具版本、源码哈希、payload哈希、编译和三项运行命令；`metrics.json`为正常流程计数。`corrupt_readback.log`中的Fatal为预期负测试，必须是第4个word数据不符，超时或无条件PASS都不合格。回放输入为`feature_2k.memh`；原始payload保留在本地staging。W2 FIFO使用生产深度2048；其他DMA客户端关闭或静置，不能外推CPU/视频并发资格。
