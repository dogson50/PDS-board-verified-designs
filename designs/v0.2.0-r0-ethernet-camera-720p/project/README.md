# B044 PDS 工程入口

使用 PDS 2025.2 打开本目录中的：

~~~text
ethernet_rx_r0_hdmi_b044.pds
~~~

也可以打开 BUILD_INPUT_PROJECT.pds，它是本次构建使用的输入工程副本。

请不要双击：

~~~text
colorbar2hdmi_ddr_test.fdc
~~~

.fdc 是约束文件，不是 PDS 工程文件，因此直接打开会出现 “is not PDS project file” 初始化错误。

工程源码和 IP 相对于当前 project/ 目录保存：

- source/
- ipcore/
- ethernet_rx_r0_hdmi_b044.pds
- colorbar2hdmi_ddr_test.fdc（仅约束文件）