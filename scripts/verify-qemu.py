#!/usr/bin/env python3
import os
import pty
import re
import select
import signal
import subprocess
import sys
import time

PROJECT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUN_QEMU = os.path.join(PROJECT_DIR, "scripts", "run-qemu.sh")

def run_expect(timeout_s=240):
    master_fd, slave_fd = pty.openpty()
    proc = subprocess.Popen(
        [RUN_QEMU],
        stdin=slave_fd,
        stdout=slave_fd,
        stderr=slave_fd,
        close_fds=True,
        start_new_session=True,
    )
    os.close(slave_fd)

    buf = b""
    logged_in = False
    demo_started = False
    demo_passed = False
    start_time = time.time()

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

                if not logged_in and "login:" in text[-200:]:
                    logged_in = True
                    time.sleep(0.5)
                    os.write(master_fd, b"root\n")
                elif logged_in and not demo_started and re.search(r"root@[^#]+#\s*$", text[-120:]):
                    demo_started = True
                    time.sleep(0.5)
                    cmd = (
                        b"uname -a && nproc && ls -l /lib/firmware/image_echo_test && "
                        b"r5-freertos-demo; echo DEMO_EXIT=$?\n"
                    )
                    os.write(master_fd, cmd)
                elif demo_started and "DEMO_EXIT=0" in text:
                    demo_passed = True
                    time.sleep(0.5)
                    os.write(master_fd, b"\x01x")
                    break
                elif demo_started and re.search(r"DEMO_EXIT=[1-9]", text):
                    break
            elif proc.poll() is not None:
                break
    finally:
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

    return demo_passed

if __name__ == "__main__":
    ok = run_expect(240)
    print("\n=== ZCU106 A53 Linux + R5 FreeRTOS QEMU Demo:", "PASSED ===" if ok else "FAILED ===")
    sys.exit(0 if ok else 1)
