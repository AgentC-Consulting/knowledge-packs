#!/usr/bin/env python3
"""Fail the build if any GitHub Actions job in this repo can run unbounded.

WHY THIS EXISTS
---------------
A benchmark job in this repo hung to GitHub's 6-hour job ceiling on every one of
its nine runs. It burned 3,926 of the 4,953 Actions minutes this repo has ever
spent (79%), and it never once completed. June 2026 alone spent 3,391 minutes
against a free 2,000/month allowance that is not topped up.

The proximate bug was a shell glob in bench/run_micro.sh. The reason it cost six
hours instead of six minutes is that no job in this repo declared
`timeout-minutes`, so GitHub applied its 360-minute default.

Adding `timeout-minutes` by hand fixes today. This gate fixes tomorrow: a job
added later without a cap fails CI instead of quietly re-arming the same trap.

WHAT IT ENFORCES
----------------
1. Every job that occupies a runner (`runs-on:`) declares `timeout-minutes:`.
2. Every declared timeout is a positive integer at or under MAX_TIMEOUT, so
   "capped" cannot mean "capped at 359".
3. Every workflow that can be triggered automatically declares a `concurrency`
   group with `cancel-in-progress: true`, so superseded runs stop billing.

A job that delegates to a reusable local workflow (`uses: ./.github/...`) has no
`runs-on` of its own and is exempt here -- the workflow it calls is itself
scanned by this gate, so the cap is enforced where the runner actually lives.

NO THIRD-PARTY IMPORTS. PyYAML is present on today's ubuntu-latest image but is
not contractually part of it, and a gate that can fail to import is a gate that
can be skipped. This parses the block structure directly, which is sufficient:
it only needs to know which keys sit inside which job.
"""

import os
import re
import sys

# Ceiling on the ceiling. Nothing in this pipeline has ever legitimately taken
# more than ~11 minutes; 60 leaves room for a genuinely long job to be added
# deliberately, while making GitHub's 360-minute default unreachable.
MAX_TIMEOUT = 60

WORKFLOW_DIR = os.path.join(".github", "workflows")

# Triggers that fire without a human deciding to spend the minutes. A workflow
# that ONLY runs on workflow_dispatch is started by a person who is watching, so
# it still needs job caps but does not need run-cancelling concurrency.
AUTOMATIC_TRIGGERS = ("push", "pull_request", "pull_request_target", "schedule")


def strip_comment(line):
    """Remove a trailing '# ...' comment when it is not inside a quoted string."""
    out, quote = [], None
    for ch in line:
        if quote:
            out.append(ch)
            if ch == quote:
                quote = None
        elif ch in "\"'":
            quote = ch
            out.append(ch)
        elif ch == "#":
            break
        else:
            out.append(ch)
    return "".join(out)


def indent_of(line):
    return len(line) - len(line.lstrip(" "))


def scan(path):
    """Return (problems, job_count, runs_on_count, timeout_count) for one file."""
    problems = []
    with open(path, encoding="utf-8") as fh:
        raw = fh.read().splitlines()

    lines = [strip_comment(ln).rstrip() for ln in raw]

    # --- top-level keys -----------------------------------------------------
    top_level = {}
    for i, ln in enumerate(lines):
        if not ln.strip() or indent_of(ln) != 0:
            continue
        m = re.match(r"^([A-Za-z_][\w-]*):(.*)$", ln)
        if m:
            top_level[m.group(1)] = (i, m.group(2).strip())

    if "jobs" not in top_level:
        return problems, 0, 0, 0

    # --- does this workflow start itself? -----------------------------------
    on_idx = top_level.get("on", top_level.get("true"))  # YAML 1.1 reads `on` as True
    automatic = False
    if on_idx is not None:
        start, inline = on_idx[0], on_idx[1]
        if inline:
            automatic = any(t in inline for t in AUTOMATIC_TRIGGERS)
        else:
            for ln in lines[start + 1:]:
                if ln.strip() and indent_of(ln) == 0:
                    break
                key = ln.strip().lstrip("- ").split(":")[0].strip()
                if key in AUTOMATIC_TRIGGERS:
                    automatic = True

    # A reusable workflow runs inside its CALLER's run. Giving it its own
    # `concurrency` group can cancel the caller's job -- e.g. a direct push to
    # main and ci.yml's `uses:` of the same file would land in one group and
    # kill each other. The caller owns cancellation; the callee owns its cap.
    reusable = "workflow_call" in "\n".join(
        lines[on_idx[0]:on_idx[0] + 12]
    ) if on_idx is not None else False

    if automatic and not reusable:
        if "concurrency" not in top_level:
            problems.append(
                "no top-level `concurrency:` group -- superseded runs keep billing"
            )
        else:
            c_start = top_level["concurrency"][0]
            body = []
            for ln in lines[c_start + 1:]:
                if ln.strip() and indent_of(ln) == 0:
                    break
                body.append(ln)
            blob = top_level["concurrency"][1] + "\n".join(body)
            # GitHub's documented Pages deployment pattern pins `group: pages`
            # with `cancel-in-progress: false` on purpose: cancelling a deploy
            # mid-flight can leave the published site half-written. That is a
            # correctness requirement, not an oversight, so it is exempt --
            # and only for a group named exactly `pages`.
            pages_deploy = re.search(r"group:\s*pages\s*$", blob, re.M)
            if pages_deploy:
                pass
            elif "cancel-in-progress: true" not in blob:
                problems.append(
                    "`concurrency:` present but missing `cancel-in-progress: true`"
                )

    # --- walk the jobs ------------------------------------------------------
    jobs_line = top_level["jobs"][0]
    job_starts = []
    job_indent = None
    for i in range(jobs_line + 1, len(lines)):
        ln = lines[i]
        if not ln.strip():
            continue
        ind = indent_of(ln)
        if ind == 0:
            break  # left the jobs: block
        if job_indent is None:
            job_indent = ind
        if ind == job_indent and re.match(r"^[A-Za-z_][\w-]*:", ln.strip()):
            job_starts.append((i, ln.strip().split(":")[0]))

    job_starts.append((len(lines), None))  # sentinel closing the last job

    runs_on_total = timeout_total = 0
    for (start, name), (end, _) in zip(job_starts, job_starts[1:]):
        body = lines[start + 1:end]
        keys = {}
        for ln in body:
            if not ln.strip():
                continue
            if indent_of(ln) != job_indent + 2:
                continue  # nested deeper: belongs to steps/services/with
            m = re.match(r"^([A-Za-z_][\w-]*):(.*)$", ln.strip())
            if m:
                keys[m.group(1)] = m.group(2).strip()

        has_runner = "runs-on" in keys
        delegates = "uses" in keys

        if has_runner:
            runs_on_total += 1
        if "timeout-minutes" in keys:
            timeout_total += 1

        if not has_runner:
            if not delegates:
                problems.append(
                    "job `%s` declares neither `runs-on` nor `uses` -- cannot "
                    "verify it is bounded" % name
                )
            continue

        if "timeout-minutes" not in keys:
            problems.append(
                "job `%s` occupies a runner with no `timeout-minutes` -- "
                "GitHub will let it run for 360 minutes" % name
            )
            continue

        value = keys["timeout-minutes"]
        if not re.fullmatch(r"\d+", value):
            problems.append(
                "job `%s` has a non-literal `timeout-minutes: %s` -- an "
                "expression can evaluate to empty and restore the 360-minute "
                "default" % (name, value)
            )
        elif not 0 < int(value) <= MAX_TIMEOUT:
            problems.append(
                "job `%s` has `timeout-minutes: %s`, outside the allowed "
                "1..%d" % (name, value, MAX_TIMEOUT)
            )

    return problems, len(job_starts) - 1, runs_on_total, timeout_total


def main():
    if not os.path.isdir(WORKFLOW_DIR):
        print("no %s directory -- nothing to gate" % WORKFLOW_DIR)
        return 0

    files = sorted(
        os.path.join(WORKFLOW_DIR, f)
        for f in os.listdir(WORKFLOW_DIR)
        if f.endswith((".yml", ".yaml"))
    )
    if not files:
        print("no workflow files found in %s" % WORKFLOW_DIR)
        return 0

    failed = False
    grand_runners = grand_timeouts = 0

    for path in files:
        problems, jobs, runners, timeouts = scan(path)
        grand_runners += runners
        grand_timeouts += timeouts
        status = "FAIL" if problems else "ok"
        print(
            "%-44s %-4s  jobs=%-2d runs-on=%-2d timeout-minutes=%d"
            % (path, status, jobs, runners, timeouts)
        )
        for p in problems:
            print("::error file=%s::%s" % (path, p))
            print("    - %s" % p)
            failed = True

    print()
    print("TOTAL runs-on=%d  timeout-minutes=%d" % (grand_runners, grand_timeouts))

    if failed:
        print()
        print("Unbounded CI jobs are how this repo spent 3,926 minutes on a job")
        print("that never completed. Add `timeout-minutes:` to every job.")
        return 1

    print("Every job that occupies a runner is bounded.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
