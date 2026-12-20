#!/usr/bin/env python3
"""Automated multi-arch QEMU verification for dev and hardened HSM images."""

import argparse
import os
import pty
import re
import select
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time

PROJECT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUN_QEMU = os.path.join(PROJECT_DIR, "scripts", "run-qemu.sh")


def _boot_security_checks(log):
    return {
        "bl31_xpu_seen": "NOTICE:  BL31: HSM " in log and any(
            m in log for m in ("XMPUs configured and locked", "firewalls configured and locked", "already locked by FSBL")
        ),
        "uboot_of_separate": "devicetree: separate" in log,
        "fit_rsa4096_ok": "sha256,rsa4096:fit+ OK" in log,
    }


def _run_qemu_pty(image, on_chunk, timeout_s=240):
    master_fd, slave_fd = pty.openpty()
    proc = subprocess.Popen(
        [RUN_QEMU, image],
        stdin=slave_fd,
        stdout=slave_fd,
        stderr=slave_fd,
        close_fds=True,
        start_new_session=True,
    )
    os.close(slave_fd)

    buf = b""
    start_time = time.time()
    passed = False

    try:
        while time.time() - start_time < timeout_s:
            rlist, _, _ = select.select([master_fd], [], [], 1.0)
            if rlist:
                try:
                    chunk = os.read(master_fd, 4096)
                except OSError:
                    break
                if not chunk:
                    break
                sys.stdout.buffer.write(chunk)
                sys.stdout.buffer.flush()
                buf += chunk
                text = buf.decode("utf-8", errors="replace")
                done, ok = on_chunk(master_fd, text)
                if done:
                    passed = ok
                    break
            elif proc.poll() is not None:
                break
    finally:
        if proc.poll() is None:
            try:
                proc.wait(timeout=3)
            except Exception:
                pass
        if proc.poll() is None:
            try:
                os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
            except Exception:
                pass
            try:
                proc.wait(timeout=5)
            except Exception:
                try:
                    os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
                except Exception:
                    pass
        os.close(master_fd)

    return passed, buf.decode("utf-8", errors="replace")


def verify_dev(timeout_s=240):
    state = {"logged_in": False, "demo_started": False}

    def on_chunk(master_fd, text):
        if not state["logged_in"] and "login:" in text[-200:]:
            state["logged_in"] = True
            time.sleep(0.5)
            os.write(master_fd, b"root\n")
        elif (
            state["logged_in"]
            and not state["demo_started"]
            and re.search(r"root@[^#]+#\s*$", text[-120:])
        ):
            state["demo_started"] = True
            time.sleep(0.5)
            cmd = (
                b"uname -a && nproc && ls -l /lib/firmware/image_echo_test && "
                b"r5-freertos-demo; echo DEMO_EXIT=$?\n"
            )
            os.write(master_fd, cmd)
        elif state["demo_started"] and "DEMO_EXIT=0" in text:
            time.sleep(0.5)
            os.write(master_fd, b"\x01x")
            return True, True
        elif state["demo_started"] and re.search(r"DEMO_EXIT=[1-9]", text):
            return True, False
        return False, False

    demo_ok, log = _run_qemu_pty("zcu106-hsm-image-dev", on_chunk, timeout_s=timeout_s)
    checks = {"demo_ok": demo_ok, **_boot_security_checks(log)}
    print("\n=== ZCU106 Dev Checks:", checks, "===")
    ok = all(checks.values())
    print("=== ZCU106 Dev QEMU Demo:", "PASSED ===" if ok else "FAILED ===")
    return ok


def verify_prod(timeout_s=240):
    state = {"sent_user": False, "sent_empty_pw": False, "blocked": False}

    def on_chunk(master_fd, text):
        tail = text[-200:]
        if not state["sent_user"] and "login:" in tail:
            state["sent_user"] = True
            time.sleep(0.3)
            os.write(master_fd, b"root\n")
        elif state["sent_user"] and not state["sent_empty_pw"]:
            if "Password:" in tail:
                state["sent_empty_pw"] = True
                state["blocked"] = True
                time.sleep(0.3)
                os.write(master_fd, b"\n")
            elif "Login incorrect" in tail:
                state["blocked"] = True
                return True, True
            elif re.search(r"root@[^#]+#\s*$", text[-120:]):
                state["blocked"] = False
                return True, False
        elif state["sent_empty_pw"]:
            if "Login incorrect" in tail:
                time.sleep(0.3)
                os.write(master_fd, b"\x01x")
                return True, True
            if re.search(r"root@[^#]+#\s*$", text[-120:]):
                state["blocked"] = False
                return True, False
        return False, False

    login_ok, log = _run_qemu_pty("zcu106-hsm-image", on_chunk, timeout_s=timeout_s)
    checks = {
        **_boot_security_checks(log),
        "dm_init_seen": "device-mapper: ioctl: dm-0 (vroot) is ready" in log,
        "verity_root_seen": "EXT4-fs (dm-0)" in log and "root=/dev/dm-0" in log,
        "ro_seen": "EXT4-fs (dm-0)" in log and "mounted filesystem" in log,
        "rproc_seen": "remoteproc0" in log or "r5f@0" in log,
        "partuuid_verity_seen": "dm-mod.waitfor=PARTUUID=" in log,
        "oops_panic_seen": "oops=panic" in log,
        "uart0_only": "ff000000.serial" in log and "ff010000.serial" not in log,
        "no_headless_bus_nodes": all(
            dev not in log
            for dev in ("fd4b0000.gpu", "fd0c0000.ahci", "ff9d0000.usb", "fd4a0000.display")
        ),
        "no_udhcpc_seen": "udhcpc:" not in log,
        "no_init_fatal_sh": "init_fatal_sh" not in log,
        "passwordless_root_blocked": login_ok and state["blocked"],
    }
    print("\n=== ZCU106 Prod dm-verity Checks:", checks, "===")
    ok = all(checks.values())
    print("=== ZCU106 Prod QEMU Verification:", "PASSED ===" if ok else "FAILED ===")
    return ok


def _run_tampered_prod_qemu(mutate_fn, on_chunk, timeout_s=150):
    deploy_dir = os.path.join(
        PROJECT_DIR, "build", "tmp", "deploy", "images", "zynqmp-zcu106-hsm-multidomain"
    )
    wic_src = os.path.join(
        deploy_dir, "zcu106-hsm-image-zynqmp-zcu106-hsm-multidomain.rootfs.wic.qemu-sd"
    )
    qb_src = os.path.join(
        deploy_dir, "zcu106-hsm-image-zynqmp-zcu106-hsm-multidomain.rootfs.qemuboot.conf"
    )
    if not os.path.isfile(wic_src) or not os.path.isfile(qb_src):
        print(f"Missing prod wic/qemuboot artifacts in {deploy_dir}", file=sys.stderr)
        return False, ""

    tmp_dir = tempfile.mkdtemp(prefix="hsm-tamper-")
    try:
        for entry in os.listdir(deploy_dir):
            if ".wic" in entry or entry.endswith(".qemuboot.conf"):
                continue
            os.symlink(os.path.join(deploy_dir, entry), os.path.join(tmp_dir, entry))

        wic_dst = os.path.join(tmp_dir, "zcu106-hsm-image-tampered.rootfs.wic.qemu-sd")
        qb_dst = os.path.join(tmp_dir, "zcu106-hsm-image-tampered.rootfs.qemuboot.conf")
        shutil.copyfile(os.path.realpath(wic_src), wic_dst)
        mutate_fn(tmp_dir, wic_dst)

        lines = []
        with open(qb_src, "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("deploy_dir_image ="):
                    lines.append(f"deploy_dir_image = {tmp_dir}\n")
                elif line.startswith(("image_link_name =", "image_name =")):
                    k = line.split("=", 1)[0].strip()
                    lines.append(f"{k} = zcu106-hsm-image-tampered.rootfs\n")
                elif line.startswith(("staging_bindir_native =", "staging_dir_host =", "staging_dir_native =", "uninative_loader =")):
                    k, v = line.split("=", 1)
                    abs_v = os.path.normpath(os.path.join(deploy_dir, v.strip()))
                    lines.append(f"{k.strip()} = {abs_v}\n")
                else:
                    lines.append(line)
        with open(qb_dst, "w", encoding="utf-8") as f:
            f.writelines(lines)

        return _run_qemu_pty(qb_dst, on_chunk, timeout_s=timeout_s)
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)


def verify_negative_tamper(timeout_s=150):
    def _flip_file_byte(path, offset):
        with open(path, "r+b") as f:
            f.seek(offset)
            b = f.read(1)
            f.seek(offset)
            f.write(bytes([b[0] ^ 0xFF]))

    def mutate_fit(tmp_dir, wic_dst):
        with open(wic_dst, "rb") as f:
            mbr = f.read(512)
        p1_lba = struct.unpack_from("<I", mbr, 446 + 8)[0]
        p1_spec = f"{wic_dst}@@{p1_lba * 512}"
        fit_tmp = os.path.join(tmp_dir, "image.ub")
        subprocess.run(["mcopy", "-i", p1_spec, "::image.ub", fit_tmp], check=True)
        off = min(4096, os.path.getsize(fit_tmp) - 1)
        _flip_file_byte(fit_tmp, off)
        subprocess.run(["mcopy", "-o", "-i", p1_spec, fit_tmp, "::image.ub"], check=True)

    def on_fit_chunk(master_fd, text):
        if "ERROR: Verified FIT boot failed" in text:
            time.sleep(0.3)
            os.write(master_fd, b"\x01x")
            return True, True
        if "Starting kernel" in text:
            time.sleep(0.3)
            os.write(master_fd, b"\x01x")
            return True, False
        return False, False

    fit_rejected, fit_log = _run_tampered_prod_qemu(mutate_fit, on_fit_chunk, timeout_s=timeout_s)
    fit_checks = {
        "uboot_of_separate": "devicetree: separate" in fit_log,
        "tampered_fit_rejected": fit_rejected and ("Bad Data Hash" in fit_log or "ERROR: Verified FIT boot failed" in fit_log),
        "kernel_not_started": "Starting kernel" not in fit_log,
    }
    print("\n=== ZCU106 Negative FIT Tamper Checks:", fit_checks, "===")

    def mutate_verity(_tmp_dir, wic_dst):
        with open(wic_dst, "rb") as f:
            mbr = f.read(512)
        # MBR entry 1 (Partition 2) sits at offset 446 + 16; flip ext4 block 0 byte
        p2_lba = struct.unpack_from("<I", mbr, 446 + 16 + 8)[0]
        _flip_file_byte(wic_dst, (p2_lba * 512) + 1024)

    def on_verity_chunk(master_fd, text):
        if "Kernel panic - not syncing:" in text:
            time.sleep(0.3)
            os.write(master_fd, b"\x01x")
            return True, True
        if "login:" in text[-200:]:
            time.sleep(0.3)
            os.write(master_fd, b"\x01x")
            return True, False
        return False, False

    verity_panicked, verity_log = _run_tampered_prod_qemu(mutate_verity, on_verity_chunk, timeout_s=timeout_s)
    verity_checks = {
        "fit_rsa4096_ok": "sha256,rsa4096:fit+ OK" in verity_log,
        "verity_corruption_detected": "corrupted" in verity_log and "device-mapper: verity:" in verity_log,
        "kernel_panicked": verity_panicked and "Kernel panic - not syncing:" in verity_log,
        "rootfs_login_blocked": "login:" not in verity_log,
    }
    print("\n=== ZCU106 Negative dm-verity Tamper Checks:", verity_checks, "===")
    ok = all(fit_checks.values()) and all(verity_checks.values())
    print("=== ZCU106 Negative Tamper Verification:", "PASSED ===" if ok else "FAILED ===")
    return ok


def main():
    parser = argparse.ArgumentParser(description="Verify ZCU106 HSM images on QEMU.")
    parser.add_argument(
        "image",
        nargs="?",
        default="zcu106-hsm-image-dev",
        choices=["zcu106-hsm-image-dev", "zcu106-hsm-image"],
        help="Target image to verify (default: zcu106-hsm-image-dev)",
    )
    parser.add_argument(
        "--all",
        action="store_true",
        help="Verify both development and production dm-verity images sequentially",
    )
    parser.add_argument(
        "--negative-tamper",
        action="store_true",
        help="Verify U-Boot rejects a tampered image.ub on a temporary copy",
    )
    args = parser.parse_args()

    if args.all:
        ok = verify_dev() and verify_prod()
        if args.negative_tamper and ok:
            ok = verify_negative_tamper()
    elif args.negative_tamper:
        ok = verify_negative_tamper()
    elif args.image == "zcu106-hsm-image":
        ok = verify_prod()
    else:
        ok = verify_dev()
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
