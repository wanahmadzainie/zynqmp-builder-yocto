# SPDX-License-Identifier: GPL-2.0-only
"""Wic source plugin that populates a partition from an immutable raw image.

Works around upstream meta-xilinx-core wic/partition.py passing sector_size to
SourcePlugin.do_prepare_partition() while meta-xilinx-core rawcopy.py omits it,
and forbids --label/tune2fs mutation so dm-verity Merkle trees remain intact.
"""

import os

from wic import WicError
from wic.filemap import sparse_copy
from wic.misc import exec_cmd, get_bitbake_var
from wic.pluginbase import SourcePlugin


class RawCopyVerityPlugin(SourcePlugin):
    """Copy a raw dm-verity image into a wic partition without mutation."""

    name = "rawcopy-verity"

    @classmethod
    def do_prepare_partition(
        cls,
        part,
        source_params,
        cr,
        cr_workdir,
        oe_builddir,
        bootimg_dir,
        kernel_dir,
        rootfs_dir,
        native_sysroot,
        sector_size=512,
    ):
        del cr, oe_builddir, bootimg_dir, rootfs_dir, native_sysroot, sector_size

        if part.label:
            raise WicError(
                f"Partition {part.mountpoint} uses rawcopy-verity and must not set "
                f"--label ({part.label}); running tune2fs would invalidate dm-verity"
            )

        if "file" not in source_params:
            raise WicError("rawcopy-verity: no file sourceparam specified")

        if not kernel_dir:
            kernel_dir = get_bitbake_var("DEPLOY_DIR_IMAGE")
            if not kernel_dir:
                raise WicError("Could not find DEPLOY_DIR_IMAGE, exiting")

        src = os.path.join(kernel_dir, source_params["file"])
        if not os.path.isfile(src):
            raise WicError(f"rawcopy-verity: source image not found: {src}")

        src_name = os.path.basename(source_params["file"])
        dst = os.path.join(cr_workdir, f"{src_name}.{part.lineno}")
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        sparse_copy(src, dst)

        out = exec_cmd(f"du -Lbks {dst}")
        filesize = int(out.split()[0])
        if filesize > part.size:
            part.size = filesize

        part.source_file = dst
