#!/usr/bin/env python3
"""A whole run's failures, run once more, each on its own (tests/run calls this after a run).

About 900 tests drive a real desktop, so a whole run usually has one or two that fail once and
pass when run again, a different pair each time. One that passes the second time is a flake: it's
written in the flake log (the ones that keep coming back are the ones to fix) and doesn't fail the
run. One that fails again does.

    retry.py --out tests/out --deps pinned --flakes tests/flakes.log -- tests/run -q

Reads the run's output from <out>/run.txt ("FAIL live/dock › its_label: …" lines) and runs each
failure again as `<command> --deps <deps> --tier live --filter its_label --jobs 1`. Only the live
and visual tiers (static and unit don't flake), and only a few: more than five failing at once is
something really broken, so nothing is run again and the run's result stands.

Exits 0 when every failure passed on its own (failed.txt is emptied), 1 otherwise (failed.txt is
put back as the run left it), 2 when there was nothing it could run again (the run's result stands).
"""
import argparse
import datetime
import os
import re
import shutil
import subprocess
import sys

MOST = 5
LINE = re.compile(r"^FAIL ([a-z]+)/(.+?): (.*)$")


def failures(text):
    """The run's failures, as (tier, name, the whole line): the lines naming a test, not the
    summary ("FAIL 3/412")."""
    out = []
    for line in text.splitlines():
        m = LINE.match(line)
        if m:
            out.append((m.group(1), f"{m.group(1)}/{m.group(2)}", line))
    return out


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--deps", default="pinned")
    ap.add_argument("--flakes", required=True)
    ap.add_argument("command", nargs="+")
    a = ap.parse_args(argv)
    try:
        with open(os.path.join(a.out, "run.txt"), encoding="utf-8") as f:
            found = failures(f.read())
    except OSError:
        return 2
    if not found or len(found) > MOST or any(t not in ("live", "visual") for t, _, _ in found):
        return 2
    failed_txt = os.path.join(a.out, "failed.txt")
    first = failed_txt + ".first"
    if os.path.exists(failed_txt):
        shutil.copyfile(failed_txt, first)
    print(f"Running the {len(found)} that failed again, each on its own…", file=sys.stderr, flush=True)
    again, flakes = [], []
    for tier, name, line in found:
        what = name.split(" › ")[-1]            # the test, or the visual scene
        p = subprocess.run(a.command + ["--deps", a.deps, "--tier", tier, "--filter", what, "--jobs", "1"],
                           env=dict(os.environ, SLATE_TEST_RETRYING="1"),
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        said = p.stdout
        with open(os.path.join(a.out, "retry.txt"), "a", encoding="utf-8") as f:
            f.write(f"== {name}\n{said}\n")
        # (a run of nothing, PASS 0/0, isn't a pass: a failure outside any one test, as a class's
        # setting up, has no name to run again by)
        if p.returncode == 0 and not re.search(r"^PASS 0/", said, re.M):
            flakes.append(line)
            print(f"FLAKE {name}: failed once, passed on its own", flush=True)
        else:
            again.append(line)
            last = [l for l in said.splitlines() if LINE.match(l)]     # (its reason, not the summary)
            print(line, flush=True)
            print(f"  (and again on its own: {last[-1] if last else said.strip()[-200:]})", flush=True)
    if flakes:
        os.makedirs(os.path.dirname(os.path.abspath(a.flakes)), exist_ok=True)
        with open(a.flakes, "a", encoding="utf-8") as f:
            for line in flakes:
                # (its reason only: a wait's failure goes on with the whole state, several KB)
                said = line[len("FAIL "):].split("; state was:")[0][:300]
                f.write(f"{datetime.date.today().isoformat()}\t{a.deps}\t{said}\n")
    if not again:
        open(failed_txt, "w").close()
        print(f"PASS after running again: {len(flakes)} failed once and passed on their own ({a.flakes})")
        return 0
    if os.path.exists(first):
        shutil.copyfile(first, failed_txt)
    print(f"FAIL: {len(again)} failed again on their own, {len(flakes)} passed ({a.flakes})")
    return 1


if __name__ == "__main__":
    sys.exit(main())
