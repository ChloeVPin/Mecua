"""MECUA probe: starts the server and reports what works, as one JSON line.

{"started": bool, "tools": [...], "descriptions": bool, "cua": bool, "kit": "x.y.z" | null, "error": str | null}

It makes one JavaScript call that only reads `globalThis`; it never touches an app.
"""

import json
import os
import selectors
import subprocess
import sys
import time

server = sys.argv[1]
report = {"started": False, "tools": [], "descriptions": False, "cua": False, "kit": None, "error": None}

proc = subprocess.Popen(
    [server], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True
)
selector = selectors.DefaultSelector()
selector.register(proc.stdout, selectors.EVENT_READ, "out")
selector.register(proc.stderr, selectors.EVENT_READ, "err")
buffers = {"out": b"", "err": b""}


def send(message):
    proc.stdin.write((json.dumps(message) + "\n").encode())
    proc.stdin.flush()


def receive(want, timeout):
    end = time.time() + timeout
    while time.time() < end:
        for key, _ in selector.select(timeout=0.5):
            chunk = os.read(key.fileobj.fileno(), 65536)
            if not chunk:
                return None
            buffers[key.data] += chunk
        while b"\n" in buffers["out"]:
            line, buffers["out"] = buffers["out"].split(b"\n", 1)
            if not line.strip():
                continue
            message = json.loads(line)
            if message.get("method") == "elicitation/create":
                send({"jsonrpc": "2.0", "id": message["id"], "result": {"action": "decline"}})
            elif message.get("id") == want:
                return message
        if proc.poll() is not None:
            return None
    return None


def last_error():
    lines = [l for l in buffers["err"].decode(errors="replace").splitlines() if l.strip()]
    mine = [l for l in lines if l.lower().startswith("mecua: ")]
    if mine:
        return mine[0][len("mecua: "):]
    return lines[-1] if lines else "no output"


try:
    send({"jsonrpc": "2.0", "id": 1, "method": "initialize",
          "params": {"protocolVersion": "2025-06-18", "capabilities": {"elicitation": {}},
                     "clientInfo": {"name": "mecua-doctor", "version": "1"}}})
    if not receive(1, 60):
        report["error"] = last_error()
    else:
        report["started"] = True
        send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        send({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}})
        listed = (receive(2, 30) or {}).get("result", {}).get("tools", [])
        report["tools"] = sorted(t["name"] for t in listed)
        js = next((t for t in listed if t["name"] == "js"), None)
        report["descriptions"] = bool(js and "cua.getApp" in js.get("description", ""))
        if js:
            code = ("nodeRepl.write(JSON.stringify({cua: typeof globalThis.cua === 'object' && globalThis.cua !== null, "
                    "kit: globalThis.mecua?.version ?? null}))")
            send({"jsonrpc": "2.0", "id": 3, "method": "tools/call",
                  "params": {"name": "js", "arguments": {"title": "Checking MECUA", "code": code}}})
            result = (receive(3, 90) or {}).get("result", {})
            text = "\n".join(c.get("text", "") for c in result.get("content", []) if c.get("type") == "text")
            start = text.rfind('{"cua"')
            if start >= 0:
                state = json.loads(text[start:text.index("}", start) + 1])
                report["cua"], report["kit"] = state["cua"], state["kit"]
            elif text:
                report["error"] = text.strip().splitlines()[-1][:300]
finally:
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()

print(json.dumps(report))
