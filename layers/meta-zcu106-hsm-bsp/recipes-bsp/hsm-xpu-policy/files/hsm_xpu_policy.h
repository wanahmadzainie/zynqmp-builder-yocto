/* SPDX-License-Identifier: MIT */
/*
 * Shared ZynqMP XMPU / XPPU hardware bus firewall policy:
 *   1. DDR XMPU0..5: isolates the R5F HSM DDR enclave inside rproc0@a000000 so
 *      only RPU0 has R/W access via DDR XMPU0 (R01 for silicon SMIDs 0x00..0x0f;
 *      R02 for QEMU rpu0_ma 0x2e; R00 fallback denies RPU1/ADMA on LPD), while
 *      DDR XMPU1..5 deny APU, FPD DMA, DP/GPU/SATA/USB, and PL HP masters:
 *        - Option 2 (HSM_R5_EARLY_BOOT == 1): locks 0x0a100000..0x0affffff
 *          (15 MiB: R5 code/data + .pqc_enclave), leaving 0x0a000000..0x0a0fffff
 *          (1 MiB) for OpenAMP resource-table IPC attach.
 *        - Option 1 (HSM_R5_EARLY_BOOT == 0): locks 0x0a800000..0x0affffff
 *          (8 MiB: .pqc_enclave), leaving 0x0a000000..0x0a7fffff (8 MiB) for
 *          dynamic Linux remoteproc0 ELF loading.
 *      Note: Rxx registers are programmed BEFORE CTRL so both silicon and
 *      QEMU (xmpu_setup_postw -> xmpu_flush) activate regions atomically.
 *   2. LPD XPPU: preserves POR hardware predefined M00..M07 slots, disables
 *      unused M08..M18, sets M19=ANY, isolates UART1/TTC3/IPI1 to RPU0+PMU,
 *      IPI0 to APU+PMU, and LPD_XPPU (152), LPD_XPPU_SINK (156), and
 *      OCM_XMPU_CFG (167) control apertures to PMU-only.
 *      Note: RPU control aperture 154 (0xFF9A0000) is intentionally NOT locked
 *      inside FSBL XFsbl_ProtectionConfig() because xfsbl_handoff.c writes
 *      RPU_GLBL_CNTL / RPU_0_CFG after XFsbl_ProtectionConfig() to release R5.
 *      On silicon (CSU_VERSION.PLATFORM != 0x3) LPD_XPPU.CTRL.ENABLE is set;
 *      on QEMU (CSU_VERSION.PLATFORM == 0x3) the permission tables are still
 *      populated, while CTRL.ENABLE stays bypassed because upstream QEMU
 *      xlnx-zynqmp-xppu enforces min_access_size=4 on xppu_ap_ops and drops
 *      16-bit writes such as sdhci_writew(SDHCI_CLOCK_CONTROL).
 *   3. Locks XMPU_DDR0..5, XMPU_FPD, and XMPU_OCM via LOCK.REGWRDIS = 1 and
 *      reads back LOCK.REGWRDIS to verify configuration cannot be altered.
 *
 * Consumers must define static inline helpers BEFORE including this header:
 *   static inline uint32_t hsm_xpu_read32(uint32_t addr);
 *   static inline void     hsm_xpu_write32(uint32_t addr, uint32_t val);
 */

#ifndef HSM_XPU_POLICY_H
#define HSM_XPU_POLICY_H

#include <stdbool.h>
#include <stdint.h>

#include "hsm_xpu_config.h"

#ifndef HSM_R5_EARLY_BOOT
#define HSM_R5_EARLY_BOOT 0
#endif

#define HSM_CSU_VERSION_REG        0xFFCA0044U
#define HSM_CSU_PLATFORM_SHIFT     12U
#define HSM_CSU_PLATFORM_MASK      0x0000000FU
#define HSM_CSU_PLATFORM_QEMU      0x3U

#define HSM_R5_ENCLAVE_BASE_4K_SPLIT_LOAD 0x0000A800U /* 0x0a800000 >> 12 (8 MiB) */
#define HSM_R5_ENCLAVE_BASE_4K_EARLY_BOOT 0x0000A100U /* 0x0a100000 >> 12 (15 MiB) */
#if HSM_R5_EARLY_BOOT
#define HSM_R5_ENCLAVE_BASE_4K     HSM_R5_ENCLAVE_BASE_4K_EARLY_BOOT
#define HSM_R5_ENCLAVE_RANGE_STR   "0x0a100000..0x0affffff (early-boot 15 MiB)"
#else
#define HSM_R5_ENCLAVE_BASE_4K     HSM_R5_ENCLAVE_BASE_4K_SPLIT_LOAD
#define HSM_R5_ENCLAVE_RANGE_STR   "0x0a800000..0x0affffff (8 MiB enclave)"
#endif
/*
 * DDR XMPU regions are 1 MiB aligned (AlignCfg=1). Silicon hardware checks an
 * inclusive upper block (0x0af00000 >> 12 covers 0x0a800000..0x0affffff), while
 * QEMU xlnx-zynqmp-xmpu checks exclusive addr < end (0x0b000000 >> 12).
 */
#define HSM_R5_ENCLAVE_END_SILICON 0x0000AF00U
#define HSM_R5_ENCLAVE_END_QEMU    0x0000B000U

#define HSM_XMPU_DDR0_BASE         0xFD000000U
#define HSM_XMPU_DDR1_BASE         0xFD010000U
#define HSM_XMPU_DDR2_BASE         0xFD020000U
#define HSM_XMPU_DDR3_BASE         0xFD030000U
#define HSM_XMPU_DDR4_BASE         0xFD040000U
#define HSM_XMPU_DDR5_BASE         0xFD050000U
#define HSM_XMPU_FPD_BASE          0xFD5D0000U
#define HSM_XMPU_OCM_BASE          0xFFA70000U

#define HSM_XMPU_CTRL_OFF          0x00000000U
#define HSM_XMPU_IEN_OFF           0x00000018U
#define HSM_XMPU_LOCK_OFF          0x00000020U
#define HSM_XMPU_R00_STRT_OFF      0x00000100U
#define HSM_XMPU_R00_END_OFF       0x00000104U
#define HSM_XMPU_R00_MSTR_OFF      0x00000108U
#define HSM_XMPU_R00_CFG_OFF       0x0000010CU
#define HSM_XMPU_REGION_STRIDE     0x00000010U
#define HSM_XMPU_LOCK_REGWRDIS     0x00000001U
/* CTRL: bit3 AlignCfg=1 (1 MiB), bit1 DefWrAlwd=1, bit0 DefRdAlwd=1 */
#define HSM_XMPU_CTRL_1MB_DEF_RW   0x0000000BU

/* RPU0 AXI SMID range 0x00..0x0f (silicon) and 0x2e (QEMU rpu0_ma) */
#define HSM_SMID_RPU0_MSTR         0x03F00000U
#define HSM_SMID_QEMU_RPU0_MSTR    0x03FF002EU

/* Region CFG flags: [4]=NSChkType, [3]=RegnNS, [2]=WrAlwd, [1]=RdAlwd, [0]=En */
#define HSM_XMPU_CFG_RPU0_RW       0x0000000FU
#define HSM_XMPU_CFG_DENY_ALL      0x00000009U

#define HSM_LPD_XPPU_BASE          0xFF980000U
#define HSM_LPD_XPPU_CTRL          (HSM_LPD_XPPU_BASE + 0x00000000U)
#define HSM_LPD_XPPU_IEN           (HSM_LPD_XPPU_BASE + 0x00000018U)
#define HSM_LPD_XPPU_MSTR_BASE     (HSM_LPD_XPPU_BASE + 0x00000100U)
#define HSM_LPD_XPPU_SINK_ERR_CTRL 0xFF9CFFECU
#define HSM_LPD_XPPU_APER_BASE     (HSM_LPD_XPPU_BASE + 0x00001000U)
#define HSM_LPD_XPPU_APER_COUNT    401U

#define HSM_XPPU_PERM_ANY_NS       0x080800FFU
#define HSM_XPPU_PERM_RPU0_PMU_NS  0x08000003U
#define HSM_XPPU_PERM_APU_PMU_NS   0x080000F9U
#define HSM_XPPU_PERM_PMU_ONLY_NS  0x08000001U

typedef struct {
    uint32_t offset;
    uint32_t value;
} hsm_reg_pair_t;

typedef enum {
    HSM_XPU_STATUS_SILICON_LOCKED = 0,
    HSM_XPU_STATUS_ALREADY_LOCKED = 1,
    HSM_XPU_STATUS_QEMU_BYPASS_XPPU = 2,
    HSM_XPU_STATUS_VERIFY_FAILED = 3
} hsm_xpu_status_t;

static inline bool hsm_xpu_is_qemu(void)
{
    uint32_t ver = hsm_xpu_read32(HSM_CSU_VERSION_REG);
    return ((ver >> HSM_CSU_PLATFORM_SHIFT) & HSM_CSU_PLATFORM_MASK) == HSM_CSU_PLATFORM_QEMU;
}

static inline void hsm_xpu_set_region(uint32_t base, uint32_t region_idx,
                                      uint32_t start_4k, uint32_t end_4k,
                                      uint32_t master, uint32_t cfg)
{
    uint32_t off = region_idx * HSM_XMPU_REGION_STRIDE;
    hsm_xpu_write32(base + HSM_XMPU_R00_STRT_OFF + off, start_4k);
    hsm_xpu_write32(base + HSM_XMPU_R00_END_OFF  + off, end_4k);
    hsm_xpu_write32(base + HSM_XMPU_R00_MSTR_OFF + off, master);
    hsm_xpu_write32(base + HSM_XMPU_R00_CFG_OFF  + off, cfg);
}

static inline void hsm_xpu_program_ddr_xmpus(void)
{
    bool is_qemu = hsm_xpu_is_qemu();
    static const uint32_t deny_xmpus[] = {
        HSM_XMPU_DDR1_BASE,
        HSM_XMPU_DDR2_BASE,
        HSM_XMPU_DDR3_BASE,
        HSM_XMPU_DDR4_BASE,
        HSM_XMPU_DDR5_BASE,
    };
    uint32_t end_4k = is_qemu ? HSM_R5_ENCLAVE_END_QEMU : HSM_R5_ENCLAVE_END_SILICON;
    uint32_t i;

    /* DDR XMPU0 (LPD masters): R00=deny fallback, R01/R02=RPU0 R/W */
    hsm_xpu_set_region(HSM_XMPU_DDR0_BASE, 0U, HSM_R5_ENCLAVE_BASE_4K, end_4k,
                       0x00000000U, HSM_XMPU_CFG_DENY_ALL);
    hsm_xpu_set_region(HSM_XMPU_DDR0_BASE, 1U, HSM_R5_ENCLAVE_BASE_4K, end_4k,
                       HSM_SMID_RPU0_MSTR, HSM_XMPU_CFG_RPU0_RW);
    if (is_qemu) {
        hsm_xpu_set_region(HSM_XMPU_DDR0_BASE, 2U, HSM_R5_ENCLAVE_BASE_4K, end_4k,
                           HSM_SMID_QEMU_RPU0_MSTR, HSM_XMPU_CFG_RPU0_RW);
    }
    hsm_xpu_write32(HSM_XMPU_DDR0_BASE + HSM_XMPU_IEN_OFF,  0x0000000FU);
    hsm_xpu_write32(HSM_XMPU_DDR0_BASE + HSM_XMPU_CTRL_OFF, HSM_XMPU_CTRL_1MB_DEF_RW);

    /* DDR XMPU1..5 (APU, FPD DMA, PCIe, GPU, PL HP): deny R/W into enclave */
    for (i = 0U; i < (uint32_t)(sizeof(deny_xmpus) / sizeof(deny_xmpus[0])); i++) {
        uint32_t base = deny_xmpus[i];
        hsm_xpu_set_region(base, 0U, HSM_R5_ENCLAVE_BASE_4K, end_4k,
                           0x00000000U, HSM_XMPU_CFG_DENY_ALL);
        hsm_xpu_write32(base + HSM_XMPU_IEN_OFF,  0x0000000FU);
        hsm_xpu_write32(base + HSM_XMPU_CTRL_OFF, HSM_XMPU_CTRL_1MB_DEF_RW);
    }
}

static inline void hsm_xpu_program_lpd_xppu(void)
{
    static const hsm_reg_pair_t aper_overrides[] = {
        { 1U * 4U,   HSM_XPPU_PERM_RPU0_PMU_NS }, /* UART1 (0xff010000) -> RPU0 + PMU */
        { 20U * 4U,  HSM_XPPU_PERM_RPU0_PMU_NS }, /* TTC3  (0xff140000) -> RPU0 + PMU */
        { 48U * 4U,  HSM_XPPU_PERM_APU_PMU_NS  }, /* IPI0  (0xff300000) -> APU + PMU */
        { 49U * 4U,  HSM_XPPU_PERM_RPU0_PMU_NS }, /* IPI1  (0xff310000) -> RPU0 + PMU */
    };
    uint32_t i;

    for (i = 8U; i < 19U; i++) {
        hsm_xpu_write32(HSM_LPD_XPPU_MSTR_BASE + (i * 4U), 0x03FF03FFU);
    }
    hsm_xpu_write32(HSM_LPD_XPPU_MSTR_BASE + (19U * 4U), 0x00000000U);

    for (i = 0U; i < HSM_LPD_XPPU_APER_COUNT; i++) {
        hsm_xpu_write32(HSM_LPD_XPPU_APER_BASE + (i * 4U), HSM_XPPU_PERM_ANY_NS);
    }
    for (i = 0U; i < (uint32_t)(sizeof(aper_overrides) / sizeof(aper_overrides[0])); i++) {
        hsm_xpu_write32(HSM_LPD_XPPU_APER_BASE + aper_overrides[i].offset,
                        aper_overrides[i].value);
    }

    hsm_xpu_write32(HSM_LPD_XPPU_SINK_ERR_CTRL, 0x00000001U);
    hsm_xpu_write32(HSM_LPD_XPPU_IEN, 0x000000EFU);
}

static inline bool hsm_xpu_lock_all(void)
{
    bool is_qemu = hsm_xpu_is_qemu();
    static const uint32_t xmpu_bases[] = {
        HSM_XMPU_DDR0_BASE,
        HSM_XMPU_DDR1_BASE,
        HSM_XMPU_DDR2_BASE,
        HSM_XMPU_DDR3_BASE,
        HSM_XMPU_DDR4_BASE,
        HSM_XMPU_DDR5_BASE,
        HSM_XMPU_FPD_BASE,
        HSM_XMPU_OCM_BASE,
    };
    uint32_t i;
    bool all_locked = true;

    hsm_xpu_write32(HSM_LPD_XPPU_APER_BASE + (152U * 4U), HSM_XPPU_PERM_PMU_ONLY_NS);
    hsm_xpu_write32(HSM_LPD_XPPU_APER_BASE + (156U * 4U), HSM_XPPU_PERM_PMU_ONLY_NS);
    hsm_xpu_write32(HSM_LPD_XPPU_APER_BASE + (167U * 4U), HSM_XPPU_PERM_PMU_ONLY_NS);
    if (!is_qemu) {
        hsm_xpu_write32(HSM_LPD_XPPU_CTRL, 0x00000001U);
    }

    for (i = 0U; i < (uint32_t)(sizeof(xmpu_bases) / sizeof(xmpu_bases[0])); i++) {
        uint32_t lock_reg = xmpu_bases[i] + HSM_XMPU_LOCK_OFF;
        hsm_xpu_write32(lock_reg, HSM_XMPU_LOCK_REGWRDIS);
        /* QEMU board-zynqmp-zcu102.dtb models DDR0..5 + OCM XMPUs, but not FPD XMPU (0xFD5D0000). */
        if (is_qemu && (xmpu_bases[i] == HSM_XMPU_FPD_BASE)) {
            continue;
        }
        if ((hsm_xpu_read32(lock_reg) & HSM_XMPU_LOCK_REGWRDIS) == 0U) {
            all_locked = false;
        }
    }

    return all_locked;
}

static inline hsm_xpu_status_t hsm_apply_xpu_policy(void)
{
    if ((hsm_xpu_read32(HSM_XMPU_DDR1_BASE + HSM_XMPU_LOCK_OFF) & HSM_XMPU_LOCK_REGWRDIS) != 0U) {
        return HSM_XPU_STATUS_ALREADY_LOCKED;
    }

    hsm_xpu_program_ddr_xmpus();
    hsm_xpu_program_lpd_xppu();
    if (!hsm_xpu_lock_all()) {
        return HSM_XPU_STATUS_VERIFY_FAILED;
    }

    return hsm_xpu_is_qemu() ? HSM_XPU_STATUS_QEMU_BYPASS_XPPU : HSM_XPU_STATUS_SILICON_LOCKED;
}

#endif /* HSM_XPU_POLICY_H */
