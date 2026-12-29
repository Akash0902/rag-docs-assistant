"""Run from the repository root with Python 3.12. Never commits or pushes."""
import re
import subprocess
from pathlib import Path

src = Path(__file__).resolve().parent
root = Path.cwd()
if src == root:
    raise SystemExit("Extract the update separately and run this from your project root.")
if subprocess.check_output(["git", "branch", "--show-current"], text=True).strip() != "feature":
    raise SystemExit("Select the feature branch first.")
if subprocess.check_output(["git", "status", "--porcelain"]).strip():
    raise SystemExit("Save your existing changes first. The working tree must be clean.")
changes = {}
for path in (src / ".github/workflows").glob("*.yml"):
    target = root / path.relative_to(src)
    text = target.read_text(encoding="utf-8")
    new = path.read_text(encoding="utf-8")
    # Preserve the current AWS logic and CI triggers. Update display names by job ID.
    for job, name in re.findall(r"^  (\w+):\n    name: (.+)$", new, re.M):
        if job in ("links", "verify"):
            continue
        text, count = re.subn(rf"^  {job}:\n(?:    name: .*\n)?",
                              f"  {job}:\n    name: {name}\n", text, flags=re.M)
        if count != 1:
            raise SystemExit(f"Unexpected job layout in {target} for {job}")
    if path.name == "ci.yml":
        marker = "\n  verify:\n"
        before, sep, tail = text.partition(marker)
        if not sep or not tail.rstrip().endswith("run: bash scripts/verify.sh") or re.search(
            r"^  [\w-]+:", tail, re.M
        ) or "\n  links:" in before:
            raise SystemExit("Unexpected verification job. Compare ci.yml manually.")
        text = before + marker + new.split(marker, 1)[1]
    changes[target] = text
for path in (src / "scripts").glob("*.sh"):
    target = root / path.relative_to(src)
    if target.exists() and path.name != "verify.sh":
        raise SystemExit(f"Existing file {target}. Compare it manually.")
    changes[target] = path.read_text(encoding="utf-8")
for target, text in changes.items():
    target.write_text(text, encoding="utf-8", newline="\n")
    print(target.relative_to(root))
