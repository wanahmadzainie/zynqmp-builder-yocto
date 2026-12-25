# Default ZCU106 Cortex-R5F0 FreeRTOS + SDT SDK environment hooks
export R5_FREERTOS_LSCRIPT="${R5_FREERTOS_LSCRIPT:-${SDKTARGETSYSROOT}/usr/share/zcu106-hsm/r5f0-openamp-lscript.ld}"

_r5_flags="-DSDT -DFREERTOS_BSP -DXLNX_PLATFORM -specs=${SDKTARGETSYSROOT}/usr/include/Xilinx.spec"
case " ${CFLAGS:-} " in
    *" -DFREERTOS_BSP "*) ;;
    *) export CFLAGS="${CFLAGS:-} ${_r5_flags}" ;;
esac
case " ${CXXFLAGS:-} " in
    *" -DFREERTOS_BSP "*) ;;
    *) export CXXFLAGS="${CXXFLAGS:-} ${_r5_flags}" ;;
esac
unset _r5_flags

# Use baremetal EABI defaults instead of Poky Linux dynamic-linker flags
export LDFLAGS="-Wl,-O1 -specs=${SDKTARGETSYSROOT}/usr/include/Xilinx.spec"
