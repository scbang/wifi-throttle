#!/usr/bin/python3
"""Validate the user-writable state file for the root agent.

Prints "off", or "on <down Kbit/s> <up Kbit/s>".
"""
import os
import re
import stat
import sys
import time

path = "/Library/Application Support/@APP_NAME@/user-state/state"
MIN_KBIT, MAX_KBIT = 100, 1_000_000


def parse(raw):
    match = re.fullmatch(rb"on ([0-9]{1,7}) ([0-9]{1,7})\n", raw)
    if not match:
        return "off"
    down, up = int(match[1]), int(match[2])
    if not all(MIN_KBIT <= rate <= MAX_KBIT for rate in (down, up)):
        return "off"
    return f"on {down} {up}"


def read(path):
    try:
        # The installer gives this directory to the one user allowed to set limits.
        uid = os.stat(os.path.dirname(path)).st_uid
        fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
        try:
            info = os.fstat(fd)
            age = time.time() - info.st_mtime
            if not stat.S_ISREG(info.st_mode) or info.st_uid != uid or not 0 <= age <= 15:
                return "off"
            return parse(os.read(fd, 32))
        finally:
            os.close(fd)
    except OSError:
        return "off"


if __name__ == "__main__":
    print(read(sys.argv[1] if len(sys.argv) > 1 else path))
