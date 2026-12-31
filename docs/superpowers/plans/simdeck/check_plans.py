"""Run from any directory with Python 3.9 or later."""
import csv
import re
from graphlib import TopologicalSorter
from pathlib import Path

root = Path(__file__).resolve().parent
graph, sources, owners = {}, {}, {}
docs = sorted(root.glob("*.md"))
for path in docs:
    content = path.read_text()
    for dest, anchor in re.findall(r"\]\(([^)#]+)(?:#([^)]*))?\)", content):
        target = path.parent / dest
        if not target.is_file():
            raise ValueError(f"{path.name} missing {dest}")
        if anchor:
            headings = re.findall(r"^#+ (.+)$", target.read_text(), re.M)
            if anchor not in [re.sub("[^a-z0-9 -]", "", h.lower()).replace(" ", "-") for h in headings]:
                raise ValueError(f"Invalid anchor {dest}#{anchor}")
    parts = re.split(r"^## ([A-Z]\d\d)\n", content, flags=re.M)
    for key, body in zip(parts[1::2], parts[2::2]):
        if key in graph or body.count("- [") < 5:
            raise ValueError(f"Duplicate or incomplete {key}")
        for field in ("Proposed defaults", "Implementation contract", "second regression case", "swift test --filter"):
            if field not in body:
                raise ValueError(f"{key} missing {field}")
        requires = next(line for line in body.splitlines() if line.startswith("Requires "))
        graph[key] = re.findall(r"\[([A-Z]\d\d)\]", requires)
        owners[key] = path.name
        row = re.search(r"Report row (\d+)", requires)
        sources[key] = row[1] if row else "UI"

expected = {f"{prefix}{n:02d}" for prefix, size in zip("ACNPDQB", [6, 9, 5, 11, 2, 7, 4])
            for n in range(1, size+1)}
if set(TopologicalSorter(graph).static_order()) != set(graph) or len(graph) != 51:
    raise ValueError("Unknown dependency or incorrect task count")
ordered = [key for group in "ACNPDQB" for key in sorted(expected) if key.startswith(group)]
if any(sources.get(key) != str(n) for n, key in enumerate(ordered, 1)):
    raise ValueError("Report row mapping changed")
with (root / "evidence.csv").open() as stream:
    records = list(csv.DictReader(stream))
if len(records) != 51 or {r["id"]: r["source"] for r in records} != sources:
    raise ValueError("Evidence ledger differs from task index")
batches = (root / "ORCHESTRATOR.md").read_text().split("## Dependency batches")[-1]
done = set()
for line in batches.splitlines():
    group = re.findall(r"\[([A-Z]\d\d)\]\(([^#]+)#([a-z]\d\d)\)", line)
    for key, filename, anchor in group:
        if key in done or not set(graph[key]) <= done or filename != owners[key] or anchor != key.lower():
            raise ValueError(f"Incorrect batch entry {key}")
    done.update(key for key, _, _ in group)
if done != set(graph):
    raise ValueError("Missing batch entries")
print("51 tasks, 44 mapped rows, 102 scenario slots. Links, dependencies, batches and ledger agree.")
