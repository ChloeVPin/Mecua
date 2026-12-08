"""Remove Mecua entries from an opencode config file.

Exit codes: 0 removed, 2 nothing to remove, 1 could not read or write.
Every other key is preserved; the file is rewritten as 2-space JSON only when
something changed.
"""

import json
import sys

path = sys.argv[1]
try:
    with open(path) as f:
        data = json.load(f)
except Exception as error:
    print(error, file=sys.stderr)
    sys.exit(1)

mcp = data.get("mcp")
changed = False
if isinstance(mcp, dict):
    # V1 put servers directly under mcp; V2 nests them under mcp.servers.
    if "mecua" in mcp:
        del mcp["mecua"]
        changed = True
    servers = mcp.get("servers")
    if isinstance(servers, dict) and "mecua" in servers:
        del servers["mecua"]
        changed = True
        if not servers:
            del mcp["servers"]

if not changed:
    sys.exit(2)
try:
    with open(path, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
except Exception as error:
    print(error, file=sys.stderr)
    sys.exit(1)
