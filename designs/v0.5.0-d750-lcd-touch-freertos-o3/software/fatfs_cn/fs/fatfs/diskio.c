/*
 * Current-SoC FatFs disk adapter.
 *
 * The old ARM example used a different AHB register block at 0x40000000.
 * This adapter talks only to drivers/sdio.c, which targets the AXI2SD CSR
 * block at 0x10001000.  The first hardware integration is deliberately
 * read-only; write requests are reported as write-protected.
 */

#include "diskio.h"

#include "soc.h"
#include "sdio.h"

#define SDIO_PHYSICAL_DRIVE ((BYTE)0u)
#define SDIO_SECTOR_SIZE    ((DWORD)512u)

static DSTATUS g_disk_status = STA_NOINIT;

static int disk_buffer_is_shared_ddr(BYTE *buff, UINT count,
                                     uint32_t *destination)
{
    uint32_t address = (uint32_t)(uintptr_t)buff;
    uint32_t max_sectors =
        (SOC_CPU_SHARED_LIMIT_ADDR - SOC_CPU_SHARED_BASE_ADDR + 1u) / 512u;

    if (count == 0u || count > max_sectors || (address & 3u) != 0u ||
        address < SOC_CPU_SHARED_BASE_ADDR ||
        address > SOC_CPU_SHARED_LIMIT_ADDR) {
        return 0;
    }
    if (count > (SOC_CPU_SHARED_LIMIT_ADDR - address + 1u) / 512u) {
        return 0;
    }
    *destination = address;
    return 1;
}

static DRESULT disk_result_from_sdio(int result)
{
    switch (result) {
    case SDIO_OK:
        return RES_OK;
    case SDIO_NOT_READY:
    case SDIO_TIMEOUT:
        return RES_NOTRDY;
    case SDIO_BAD_PARAM:
        return RES_PARERR;
    default:
        return RES_ERROR;
    }
}

DSTATUS disk_initialize(BYTE pdrv)
{
    int result;

    if (pdrv != SDIO_PHYSICAL_DRIVE) {
        return STA_NOINIT;
    }

    result = sdio_init(SDIO_INIT_TIMEOUT_POLLS);
    if (result == SDIO_OK) {
        g_disk_status = 0u;
    } else {
        g_disk_status = STA_NOINIT;
    }
    return g_disk_status;
}

DSTATUS disk_status(BYTE pdrv)
{
    if (pdrv != SDIO_PHYSICAL_DRIVE) {
        return STA_NOINIT;
    }
    return g_disk_status;
}

DRESULT disk_read(BYTE pdrv, BYTE *buff, LBA_t sector, UINT count)
{
    uint32_t destination;

    if (pdrv != SDIO_PHYSICAL_DRIVE || buff == (BYTE *)0 || count == 0u) {
        return RES_PARERR;
    }
    if ((g_disk_status & STA_NOINIT) != 0u) {
        return RES_NOTRDY;
    }

    if (disk_buffer_is_shared_ddr(buff, count, &destination)) {
        return disk_result_from_sdio(
            sdio_read_to_ddr((uint32_t)sector, (uint32_t)count,
                             destination, SDIO_READ_TIMEOUT_POLLS));
    }
    return disk_result_from_sdio(
        sdio_read((uint32_t)sector, (uint32_t)count,
                  buff, SDIO_READ_TIMEOUT_POLLS));
}

DRESULT disk_write(BYTE pdrv, const BYTE *buff, LBA_t sector, UINT count)
{
    (void)buff;
    (void)sector;
    (void)count;
    if (pdrv != SDIO_PHYSICAL_DRIVE) {
        return RES_PARERR;
    }
    return RES_WRPRT;
}

DRESULT disk_ioctl(BYTE pdrv, BYTE cmd, void *buff)
{
    if (pdrv != SDIO_PHYSICAL_DRIVE) {
        return RES_PARERR;
    }

    switch (cmd) {
    case CTRL_SYNC:
        return RES_OK;
    case GET_SECTOR_SIZE:
        if (buff == (void *)0) {
            return RES_PARERR;
        }
        *(WORD *)buff = (WORD)SDIO_SECTOR_SIZE;
        return RES_OK;
    case MMC_GET_TYPE:
        if (buff == (void *)0) {
            return RES_PARERR;
        }
        *(BYTE *)buff = (BYTE)sdio_card_type();
        return RES_OK;
    case GET_SECTOR_COUNT:
        /* The current RTL does not expose CSD capacity yet. */
    case GET_BLOCK_SIZE:
    default:
        return RES_PARERR;
    }
}
