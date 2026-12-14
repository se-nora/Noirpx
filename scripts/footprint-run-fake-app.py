#!/usr/bin/env python3
"""A stand-in for `Noirpx --headless --out DIR --serve`, for
test-footprint-run.sh. FAKE_MODE picks what `state` reports: good, ceiling
(the same), zero, missing-peak, title-after-2, tick-stall or seed-change; or
what the material picker lists: sand-after-paint (nothing until a drag) or
no-material; or how it misbehaves: hang-after-2 (after two `state` replies it
accepts and never answers), hang-route (the first route command is never
answered) or route-fail (`click-tag` is refused). Its pid is left in
DIR/fake.pid.
"""
import json
import os
import socket
import sys


def state_reply(mode, call):
    reply = {"ok": True, "screen": "playing", "seed": "42", "tick": 60 * call, "width": 2686, "height": 1534,
             "footprintBytes": 500_000_000 + call, "footprintPeakBytes": 600_000_000 + call}
    if mode == "zero":
        reply["footprintBytes"] = 0
    elif mode == "missing-peak":
        del reply["footprintPeakBytes"]
    elif mode == "title-after-2" and call > 2:
        reply["screen"] = "title"
    elif mode == "tick-stall":
        reply["tick"] = 60
    elif mode == "seed-change" and call > 1:
        reply["seed"] = "43"
    elif mode not in ("good", "ceiling", "title-after-2", "seed-change", "sand-after-paint", "no-material",
                      "hang-after-2"):
        sys.exit(f"unknown FAKE_MODE: {mode}")
    return reply


def main():
    mode = os.environ["FAKE_MODE"]
    out = sys.argv[sys.argv.index("--out") + 1]
    pid = os.getpid()
    path = f"/tmp/noirpx-fpt-{pid}.sock"
    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(path)
    server.listen()
    # An abandoned fake ends by itself.
    server.settimeout(60)
    with open(os.path.join(out, "fake.pid"), "w", encoding="utf-8") as handle:
        handle.write(f"{pid}\n")
    with open(os.path.join(out, "session.json"), "w", encoding="utf-8") as handle:
        json.dump({"pid": pid, "socket": path, "out": out}, handle)
    calls = 0
    painted = False
    held = []
    try:
        while True:
            client, _ = server.accept()
            if (mode == "hang-after-2" and calls >= 2) or (mode == "hang-route" and not held):
                held.append(client)
                continue
            with client, client.makefile("rw", encoding="utf-8") as stream:
                command = stream.readline().strip()
                if command == "state":
                    calls += 1
                    reply = state_reply(mode, calls)
                elif command == "ui":
                    if mode == "no-material" or (mode == "sand-after-paint" and not painted):
                        tags = ["selectErase"]
                    else:
                        tags = ["selectMaterial:2" if mode == "sand-after-paint" else "selectMaterial:3"]
                    reply = {"ok": True, "elements": [{"tag": tag} for tag in tags]}
                elif command == "quit":
                    reply = {"ok": True, "quit": True}
                elif mode == "route-fail" and command.startswith("click-tag "):
                    reply = {"ok": False, "error": "no such tag"}
                else:
                    painted = painted or command.startswith("drag ")
                    reply = {"ok": True, "appScreen": "playing", "path": os.path.join(out, "x.png")}
                stream.write(json.dumps(reply) + "\n")
            if command == "quit":
                return
    finally:
        os.remove(path)


if __name__ == "__main__":
    main()
