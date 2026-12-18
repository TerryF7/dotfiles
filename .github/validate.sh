#!/bin/bash
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work"
cm() { chezmoi --source "$PWD" --destination "$work" "$@"; }

# Render selected targets without decrypting secrets or applying changes.
cm execute-template --init -f .chezmoi.toml.tmpl > "$work/config.toml"
cm execute-template --with-stdin -f dot_codex/modify_private_config.toml </dev/null > "$work/codex.toml"
cm execute-template --with-stdin -f dot_claude/modify_settings.json </dev/null > "$work/claude.json"
bash -n dot_claude/statusline.sh
for script in run_*.sh.tmpl; do cm execute-template -f "$script" | sh -n; done
for script in dot_z* dot_config/zsh/*; do zsh -n "$script"; done
while IFS= read -r file; do luajit -b "$file" /dev/null; done < <(find dot_config -name '*.lua')

python3.12 - "$work" <<'PY'
import json, subprocess, sys, tomllib
from pathlib import Path

for root in (Path("."), Path(sys.argv[1])):
    for file in root.rglob("*.toml"):
        if not file.name.startswith("modify_"):
            tomllib.loads(file.read_text())
    for file in root.rglob("*.json"):
        if not file.name.startswith("modify_"):
            json.loads(file.read_text())

def merge(template, local):
    cmd = ["chezmoi", "--source", str(Path.cwd()), "--destination", sys.argv[1],
           "execute-template", "--with-stdin", "-f", template]
    merged = subprocess.check_output(cmd, input=local.encode())
    assert subprocess.check_output(cmd, input=merged) == merged, template
    return merged.decode()

codex = tomllib.loads(merge("dot_codex/modify_private_config.toml", '''
model = "local-model"
model_reasoning_effort = "low"
[agents]
default_subagent_reasoning_effort = "medium"
max_concurrent_threads_per_session = 2
[mcp_servers.example]
command = "local-server"
'''))
assert codex["model"] == "local-model"
assert codex["model_reasoning_effort"] == "high"
assert codex["agents"] == {"max_concurrent_threads_per_session": 2}
assert codex["mcp_servers"]["example"]["command"] == "local-server"

for old in (False, {"commit": "", "pr": "", "sessionUrl": False}):
    local = {"env": {"EXAMPLE": "keep"}, "attribution": old}
    claude = json.loads(merge("dot_claude/modify_settings.json", json.dumps(local)))
    assert claude["env"] == local["env"]
    assert claude["attribution"] == {"pr": "", "sessionUrl": False}

lock = json.loads(Path("dot_agents/dot_skill-lock.json").read_text())
assert lock["version"] == 3 and isinstance(lock["skills"], dict)
for name, entry in lock["skills"].items():
    assert name and entry["source"] and entry["sourceType"]
    if entry.get("commit"):
        assert len(bytes.fromhex(entry["commit"])) == 20
for file in Path("dot_agents/skills/private_ntu-hpc").rglob("*"):
    if file.is_file():
        assert file.suffix == ".age" and file.read_bytes().startswith(b"-----BEGIN AGE ENCRYPTED FILE-----"), file
PY
