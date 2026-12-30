#!/usr/bin/env python3
"""Check that `zmenu --terminal` puts the screen and tty modes back however it ends.

Runs each case on a private pseudo terminal with a temp HOME, so it opens no
window and reads no user config. Usage: scripts/terminal_screen_test.py [zmenu]
"""

import fcntl
import json
import os
import pty
import select
import signal
import subprocess
import sys
import tempfile
import termios
import time

ENTER = b"\x1b[?1049h"
LEAVE = b"\x1b[?7h\x1b[2J\x1b[H\x1b[?1049l"
RULE = b"--------\r\n"
ITEMS = b"alpha\nbravo\n"


def leader(report_fd: int, stdout_mode: str, ignore_hup: bool, argv: list[str]) -> None:
    """Session leader owning the pty; outlives zmenu to read the tty modes after it."""
    os.setsid()
    fcntl.ioctl(2, termios.TIOCSCTTY, 0)
    before = modes()
    stdout = {"pipe": subprocess.PIPE, "tty": 2, "closed": subprocess.PIPE}[stdout_mode]
    if ignore_hup:
        signal.signal(signal.SIGHUP, signal.SIG_IGN)
    child = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=stdout)
    if stdout_mode == "closed":
        child.stdout.close()
    child.stdin.write(ITEMS)
    child.stdin.close()
    out = child.stdout.read() if stdout_mode == "pipe" else b""
    code = child.wait()
    report = {"code": code, "stdout": out.decode(), "restored": modes() == before}
    os.write(report_fd, json.dumps(report).encode())


def modes():
    attrs = termios.tcgetattr(2)
    # the kernel's own "input waits to be re-read" bit, set on return to line mode
    attrs[3] &= ~termios.PENDIN
    return attrs


def run(zmenu, keys=b"", sig=None, stdout_mode="pipe", ignore_hup=False, stuck=False, flags=()):
    """Start one menu, wait until it is drawn, act on it, return (report, tty bytes)."""
    with tempfile.TemporaryDirectory(prefix="zmenu-tty-") as home:
        env = {k: v for k, v in os.environ.items() if not k.startswith("GMENU_")}
        env.update(HOME=home, TMPDIR=home, XDG_CACHE_HOME=home, XDG_CONFIG_HOME=home, DO_NOT_TRACK="1")
        master, slave = pty.openpty()
        report_read, report_write = os.pipe()
        process = subprocess.Popen(
            [sys.executable, "-I", __file__, "--leader", str(report_write), stdout_mode, str(int(ignore_hup)),
             zmenu, "--terminal", "--menu-id", "tty", *flags],
            stderr=slave, env=env, cwd=home, pass_fds=[report_write],
        )
        os.close(report_write)
        screen, report = b"", b""
        acted = False
        deadline = time.monotonic() + 15
        try:
            while True:
                assert time.monotonic() < deadline, f"timed out, tty shows {screen!r}"
                ready, _, _ = select.select([master, report_read], [], [], 0.05)
                if master in ready:
                    screen += os.read(master, 4096)
                if not acted and RULE in screen.partition(RULE)[2]:
                    acted = True
                    if stuck:
                        kill_stuck(home, master)
                    if sig is not None:
                        with open(os.path.join(home, "tty.pid")) as pid_file:
                            os.kill(int(pid_file.read()), sig)
                    if ignore_hup:
                        time.sleep(0.2)
                    os.write(master, keys)
                if report_read in ready:
                    chunk = os.read(report_read, 4096)
                    if not chunk:
                        break
                    report += chunk
            # empty once the dead session's terminal is revoked
            while select.select([master], [], [], 0.05)[0] and (chunk := os.read(master, 4096)):
                screen += chunk
        finally:
            process.kill()
            process.wait()
            for fd in (master, slave, report_read):
                os.close(fd)
        return json.loads(report), screen


def kill_stuck(home, master):
    """Two kills while nobody reads the terminal, so zmenu's writes block."""
    with open(os.path.join(home, "tty.pid")) as pid_file:
        pid = int(pid_file.read())
    # enough redraws to fill the pty's output queue
    os.write(master, b"\x1b[B" * 100)
    for sig in (signal.SIGTERM, signal.SIGINT):
        time.sleep(0.3)
        os.kill(pid, sig)
    time.sleep(0.3)


def check(name, result, code, stdout="", after=b""):
    report, screen = result
    assert report["code"] == code, f"{name}: exit {report['code']}, want {code}; tty {screen!r}"
    assert report["stdout"] == stdout, f"{name}: stdout {report['stdout']!r}, want {stdout!r}"
    assert report["restored"], f"{name}: tty modes not restored"
    assert screen.count(ENTER) == 1 and screen.count(LEAVE) == 1, f"{name}: screen switches in {screen!r}"
    assert screen.index(ENTER) < screen.index(RULE), f"{name}: drawn before the alternate screen"
    # nothing but the expected message reaches the restored screen
    left = screen.partition(LEAVE)[2]
    assert left == after, f"{name}: after leaving got {left!r}, want {after!r}"
    print(f"ok {name}")


def main() -> None:
    zmenu = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "zig-out/bin/zmenu")
    check("pick, stdout captured", run(zmenu, b"\x1b[B\r"), 0, "bravo\n")
    check("pick, stdout on the terminal", run(zmenu, b"\r", stdout_mode="tty"), 0, after=b"alpha\r\n")
    check("Esc", run(zmenu, b"\x1b"), 2, after=b"Input cancelled\r\n")
    check("Ctrl-C", run(zmenu, b"\x03"), 2, after=b"Input cancelled\r\n")
    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP, signal.SIGQUIT):
        check(sig.name, run(zmenu, sig=sig), -sig)
    report, screen = run(zmenu, stuck=True)
    assert report["code"] in (-signal.SIGTERM, -signal.SIGINT) and report["restored"], report
    assert screen.count(LEAVE) == 1 and screen.endswith(LEAVE), f"stuck output: {screen[-200:]!r}"
    print("ok second kill while output is stuck")
    check("stdout pipe closed", run(zmenu, b"\r", stdout_mode="closed"), 1)
    check("no match", run(zmenu, b"zzz\r", flags=["--no-custom-selection"]), 1, after=b"zmenu: no matches\r\n")
    # as under nohup: the signal stays ignored and the menu keeps working
    check("ignored SIGHUP", run(zmenu, b"\r", sig=signal.SIGHUP, ignore_hup=True), 0, "alpha\n")

    # nothing is drawn, so there is no rule to wait for
    report, screen = run(zmenu, flags=["--auto-accept", "--initial-query", "alp"])
    assert report["code"] == 0 and report["stdout"] == "alpha\n", report
    assert b"\x1b" not in screen, f"auto-accept touched the screen: {screen!r}"
    print("ok auto-accept leaves the screen alone")


if __name__ == "__main__":
    if sys.argv[1:2] == ["--leader"]:
        leader(int(sys.argv[2]), sys.argv[3], sys.argv[4] == "1", sys.argv[5:])
    else:
        main()
