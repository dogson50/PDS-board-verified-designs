/* SPDX-License-Identifier: BSD-3-Clause
 *
 * CPU-side address contract shared by firmware and the RTL map in
 * soc_address_map.vh.  CPU pointers are byte addresses in the SoC address
 * space.  DMA/NPU descriptors use the DDR controller's local byte address;
 * software must call soc_cpu_to_ddr_offset() only for a validated DDR range.
 */
#ifndef SOC_ADDRESS_MAP_H
#define SOC_ADDRESS_MAP_H

#include <stdint.h>

#define SOC_BOOT_BASE_ADDR          UINT32_C(0x00000000)
#define SOC_BOOT_LIMIT_ADDR         UINT32_C(0x0000ffff)
/* 0x10000000-0x1000002b was the legacy DMA CSR/FIFO window. It is unmapped
 * until a dedicated peripheral/DMA control subsystem is introduced. */
#define SOC_MMIO_BASE_ADDR          UINT32_C(0x10000000)
#define SOC_MMIO_LIMIT_ADDR         UINT32_C(0x1fffffff)
#define SOC_UART_BASE_ADDR          UINT32_C(0x10000000)
#define SOC_SD_BASE_ADDR            UINT32_C(0x10001000)
#define SOC_LED_BASE_ADDR           UINT32_C(0x10002000)

#define SOC_DDR_SIZE_BYTES          UINT32_C(0x40000000) /* IP-configured 1 GiB */
#define SOC_CPU_DDR_BASE_ADDR       UINT32_C(0x80000000)
#define SOC_CPU_DDR_LIMIT_ADDR      UINT32_C(0xbfffffff)

#define SOC_VIDEO_DDR_LOCAL_BASE    UINT32_C(0x00000000)
#define SOC_VIDEO_DDR_LOCAL_LIMIT   UINT32_C(0x03ffffff)
#define SOC_CPU_PRIVATE_CACHE_BASE  UINT32_C(0x84000000)
#define SOC_CPU_PRIVATE_CACHE_LIMIT UINT32_C(0x8fffffff)
#define SOC_CPU_SHARED_BASE_ADDR    UINT32_C(0x90000000)
#define SOC_CPU_SHARED_LIMIT_ADDR   UINT32_C(0x9fffffff)
#define SOC_DMA_CACHED_BASE_ADDR    UINT32_C(0x98000000)
#define SOC_DMA_CACHED_LIMIT_ADDR   UINT32_C(0x9bffffff)

static inline int soc_cpu_ddr_range_valid(uint32_t cpu_addr, uint32_t bytes)
{
    uint64_t first = cpu_addr;
    uint64_t last = first + (uint64_t)bytes;
    return bytes != 0 && first >= SOC_CPU_DDR_BASE_ADDR &&
           last <= (uint64_t)SOC_CPU_DDR_LIMIT_ADDR + 1u;
}

static inline uint32_t soc_cpu_to_ddr_offset(uint32_t cpu_addr, uint32_t bytes)
{
    /* Callers must validate first; returning zero makes an invalid conversion
     * visible during bring-up instead of silently wrapping the address. */
    if (!soc_cpu_ddr_range_valid(cpu_addr, bytes))
        return UINT32_MAX;
    return cpu_addr - SOC_CPU_DDR_BASE_ADDR;
}

#endif /* SOC_ADDRESS_MAP_H */
