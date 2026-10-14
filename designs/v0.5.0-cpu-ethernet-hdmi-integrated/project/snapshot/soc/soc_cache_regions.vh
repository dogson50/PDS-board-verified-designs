// Shared physical memory attributes. No cached/uncached aliases.
`ifndef SOC_CACHE_REGIONS_VH
`define SOC_CACHE_REGIONS_VH
`include "soc_address_map.vh"
`define SOC_PMA_BOOT(a) (((a) >= `SOC_BOOT_BASE_ADDR) && ((a) <= `SOC_BOOT_LIMIT_ADDR))
`define SOC_PMA_PRIVATE(a,lo,hi) (((a) >= (lo)) && ((a) <= (hi)))
`define SOC_PMA_DMA(a) (((a) >= `SOC_DMA_CACHED_BASE_ADDR) && ((a) <= `SOC_DMA_CACHED_LIMIT_ADDR))
`define SOC_PMA_L1D(a,lo,hi,boot_en,dma_en) (`SOC_PMA_PRIVATE(a,lo,hi) || ((boot_en) && `SOC_PMA_BOOT(a)) || ((dma_en) && `SOC_PMA_DMA(a)))
`define SOC_PMA_L2(a,lo,hi,dma_en) (`SOC_PMA_PRIVATE(a,lo,hi) || ((dma_en) && `SOC_PMA_DMA(a)))
`define SOC_PMA_EXEC(a,lo,hi) (`SOC_PMA_BOOT(a) || `SOC_PMA_PRIVATE(a,lo,hi))
`endif
