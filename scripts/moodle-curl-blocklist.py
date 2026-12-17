#!/usr/bin/env python3
"""Print a Moodle "cURL blocked hosts list" that still blocks every private
range except the moodle-sandbox subnet.

Usage:
  python3 scripts/moodle-curl-blocklist.py                  # uses SANDBOX_SUBNET from .env
  python3 scripts/moodle-curl-blocklist.py 172.31.250.0/24  # explicit subnet
  python3 scripts/moodle-curl-blocklist.py < current.txt    # start from your current list

Without input on stdin, Moodle's default blocked hosts list is used.
Paste the output into Site administration > General > Security >
HTTP security > cURL blocked hosts list, or set it with admin/cli/cfg.php.
"""
import ipaddress
import os
import sys

MOODLE_DEFAULT = [
    "127.0.0.0/8",
    "192.168.0.0/16",
    "10.0.0.0/8",
    "172.16.0.0/12",
    "0.0.0.0",
    "localhost",
    "169.254.169.254",
    "0000::1",
]


def subnet_from_env():
    env = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".env")
    try:
        with open(env, encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if line.startswith("SANDBOX_SUBNET="):
                    return line.split("=", 1)[1].strip().strip("'\"")
    except FileNotFoundError:
        pass
    return "172.31.250.0/24"


def main():
    raw = sys.argv[1] if len(sys.argv) > 1 else subnet_from_env()
    try:
        sandbox = ipaddress.ip_network(raw, strict=True)
    except ValueError as exc:
        sys.exit(f"Invalid subnet '{raw}': {exc}")

    entries = []
    if not sys.stdin.isatty():
        entries = [l.strip() for l in sys.stdin if l.strip()]
    if not entries:
        entries = MOODLE_DEFAULT

    result, carved = [], False
    for entry in entries:
        try:
            net = ipaddress.ip_network(entry, strict=False)
        except ValueError:
            result.append(entry)  # hostnames such as "localhost"
            continue
        if net.version == sandbox.version and sandbox.subnet_of(net) and net != sandbox:
            result.extend(str(n) for n in sorted(net.address_exclude(sandbox)))
            carved = True
        elif net == sandbox:
            carved = True  # drop the sandbox subnet itself
        else:
            result.append(entry)

    if not carved:
        print(f"# note: {sandbox} was not inside any blocked range; list unchanged",
              file=sys.stderr)
    print("\n".join(result))


if __name__ == "__main__":
    main()
