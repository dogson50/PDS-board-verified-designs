from pathlib import Path
p=Path(r'E:/vivado_fpga_projects/cpu_d2el_research/soc/D714_D635_CPU170_BUS170_RELEASE/snapshot/ipcore/cpu170_pll/cpu170_pll.idf')
s=p.read_text()
s=s.replace('cpu200_pll','cpu170_pll')
s=s.replace('<value>200.00000000</value>','<value>170.00000000</value>')
s=s.replace('<value>5.0</value>','<value>5.875</value>')
# Only exact integer ratio in the STATIC_RATIO0 advanced field is changed by XML context below.
s=s.replace('<name>STATIC_RATIO0_advancedPage</name>\n            <type>int</type>\n            <value>5</value>', '<name>STATIC_RATIO0_advancedPage</name>\n            <type>int</type>\n            <value>5.875</value>')
p.write_text(s)
