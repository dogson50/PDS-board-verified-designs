# B044 global-fabric clock trial

B044 is isolated from B039 and changes only `USE_REGIONAL_CLK(1)` to
`USE_REGIONAL_CLK(0)` in the raw-RXC receiver. The IO capture remains on the
raw PHY RXC; the recovered fabric/parser clock uses the global clock buffer.
Runtime PORT64 and the B039 PHY-ready recovery, packet CDC, DDR, HDMI and
accepted-R0 return logic are unchanged. This is a discriminating clock-tree
trial, not a release claim.
