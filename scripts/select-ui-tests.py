#!/usr/bin/env python3
"""Select the app tests a CI run executes and keep the UI test list complete."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import re
import sys


SETS = ("pr", "nightly", "weekly")
UNIT_TEST_SECONDS = 90
CLASS = re.compile(r"\bclass\s+(\w+)\s*:")
TEST = re.compile(r"^\s*(?:@\w+\s+)*func\s+(test\w+)\s*\(")


@dataclass(frozen=True)
class Entry:
    name: str
    first_set: str
    seconds: int


def tests_in_source(directory: Path) -> set[str]:
    found: set[str] = set()
    for path in sorted(directory.glob("*.swift")):
        owner = None
        for line in path.read_text().splitlines():
            if match := CLASS.search(line):
                owner = match[1]
            elif owner and (match := TEST.match(line)):
                found.add(f"{owner}/{match[1]}")
    return found


def parse(text: str) -> list[Entry]:
    entries = []
    for number, line in enumerate(text.splitlines(), 1):
        if not line.strip():
            continue
        fields = line.split()
        if len(fields) != 3 or fields[0] not in SETS or not fields[1].isdigit():
            raise ValueError(f"line {number}: expected '<{'|'.join(SETS)}> <seconds> <Class/test>'")
        entries.append(Entry(name=fields[2], first_set=fields[0], seconds=int(fields[1])))
    return entries


def problems(entries: list[Entry], source: set[str]) -> list[str]:
    names = [entry.name for entry in entries]
    listed = set(names)
    return (
        [f"listed twice: {name}" for name in sorted(listed) if names.count(name) > 1]
        + [f"listed but not in HealthCompUITests: {name}" for name in sorted(listed - source)]
        + [f"not listed: {name}" for name in sorted(source - listed)]
    )


def select(entries: list[Entry], run: str, shard: int = 1, shards: int = 1) -> list[str]:
    included = SETS[: SETS.index(run) + 1]
    chosen = [entry for entry in entries if entry.first_set in included]
    loads = [UNIT_TEST_SECONDS] + [0] * (shards - 1)
    parts: list[list[str]] = [[] for _ in range(shards)]
    for entry in sorted(chosen, key=lambda entry: (-entry.seconds, entry.name)):
        lightest = loads.index(min(loads))
        loads[lightest] += entry.seconds
        parts[lightest].append(entry.name)
    return sorted(parts[shard - 1])


def main(arguments: list[str]) -> int:
    root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", choices=("check", *SETS))
    parser.add_argument("--shard", default="1/1", help="part of the run, such as 2/3; the first part also runs the unit tests")
    options = parser.parse_args(arguments)
    entries = parse((root / "scripts/ui-tests.txt").read_text())
    if found := problems(entries, tests_in_source(root / "HealthCompUITests")):
        print("scripts/ui-tests.txt does not match HealthCompUITests:", *found, sep="\n  ", file=sys.stderr)
        return 1
    if options.run == "check":
        return 0
    shard, shards = map(int, options.shard.split("/"))
    if not 1 <= shard <= shards:
        parser.error("--shard must be between 1/N and N/N")
    if shard == 1:
        print("-only-testing:HealthCompTests")
    print(*(f"-only-testing:HealthCompUITests/{name}" for name in select(entries, options.run, shard, shards)), sep="\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
