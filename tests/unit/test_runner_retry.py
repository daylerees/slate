"""tests/run's rerun of a whole run's failures (tests/lib/retry.py): each failure is run once
more on its own; one that passes is a flake, logged, and the run passes; one that fails again
fails it. Static and unit failures, or more than five, are left as they are. A stand-in for
tests/run says how each test does on its own, so nothing really runs."""
import os
import sys

import slate
from slate import Case, run

RETRY = slate.path("tests", "lib", "retry.py")
# The stand-in: passes the tests named in $PASSES on their own, fails the rest; logs each call
AGAIN = """#!/bin/sh
echo "$*" >> "{log}"
while [ $# -gt 0 ]; do [ "$1" = --filter ] && what=$2; shift; done
case " $PASSES " in *" $what "*) echo "PASS 1/1"; exit 0 ;; esac
[ "$what" = setUpClass ] && {{ echo "PASS 0/0"; exit 0; }}
echo "FAIL live/x › $what: still broken"; echo "FAIL 0/1"; exit 1
"""


class Retry(Case):
    scratch = True

    def setUp(self):
        super().setUp()
        self.out = os.path.join(self.h.dir, "out")
        os.makedirs(self.out)
        self.log = os.path.join(self.h.dir, "calls.log")
        self.flakes = os.path.join(self.h.dir, "flakes.log")
        self.again = os.path.join(self.h.dir, "again")
        with open(self.again, "w") as f:
            f.write(AGAIN.format(log=self.log))
        os.chmod(self.again, 0o755)
        with open(os.path.join(self.out, "failed.txt"), "w") as f:
            f.write("tests.live.test_x.X.test_a\n")

    def retry(self, run_said, passes=""):
        with open(os.path.join(self.out, "run.txt"), "w") as f:
            f.write(run_said)
        return run([sys.executable, RETRY, "--out", self.out, "--deps", "latest", "--flakes", self.flakes,
                    "--", self.again, "-q"], env=dict(self.h.env, PASSES=passes), timeout=60)

    def calls(self):
        return open(self.log).read().splitlines() if os.path.exists(self.log) else []

    def flaked(self):
        return open(self.flakes).read().splitlines() if os.path.exists(self.flakes) else []

    def failed_txt(self):
        return open(os.path.join(self.out, "failed.txt")).read()

    def test_a_flake_passes_the_run_and_is_logged(self):
        code, out = self.retry("FAIL live/lists › its_password: timed out\n"
                               "FAIL visual/visual › scenes › portal-chooser: timed out\nFAIL 2/900\n",
                               passes="its_password portal-chooser")
        self.assertEqual(code, 0, out)
        self.assertIn("PASS after running again: 2", out)
        self.assertEqual(self.calls(), ["-q --deps latest --tier live --filter its_password --jobs 1",
                                        "-q --deps latest --tier visual --filter portal-chooser --jobs 1"])
        log = self.flaked()
        self.assertEqual(len(log), 2)
        self.assertRegex(log[0], r"^\d{4}-\d\d-\d\d\tlatest\tlive/lists › its_password: timed out$")
        self.assertEqual(self.failed_txt(), "", "nothing left to run with --failed")

    def test_the_log_keeps_the_reason_not_the_state(self):
        self.retry('FAIL live/lists › its_password: timed out waiting for Enter; state was: {"screens": ' + "x" * 5000 + "}\n"
                   "FAIL 1/900\n", passes="its_password")
        self.assertTrue(self.flaked()[0].endswith("live/lists › its_password: timed out waiting for Enter"), self.flaked())

    def test_one_failing_again_fails_the_run(self):
        code, out = self.retry("FAIL live/lists › its_password: timed out\n"
                               "FAIL live/dock › its_label: too wide\nFAIL 2/900\n", passes="its_password")
        self.assertEqual(code, 1, out)
        self.assertIn("FAIL live/dock › its_label: too wide", out)
        self.assertIn("and again on its own: FAIL live/x › its_label: still broken", out)
        self.assertIn("FAIL: 1 failed again on their own, 1 passed", out)
        self.assertEqual(len(self.flaked()), 1, "the one that passed is still a flake")
        self.assertEqual(self.failed_txt(), "tests.live.test_x.X.test_a\n", "failed.txt as the run left it")

    def test_a_run_of_nothing_is_not_a_pass(self):
        code, out = self.retry("FAIL live/dock › setUpClass: couldn't start\nFAIL 1/900\n", passes="")
        self.assertEqual(code, 1, out)
        self.assertEqual(self.flaked(), [])

    def test_static_or_unit_failures_stand(self):
        code, _ = self.retry("FAIL static/look › hover: a fade\nFAIL live/lists › its_password: x\nFAIL 2/900\n",
                             passes="its_password")
        self.assertEqual((code, self.calls()), (2, []))

    def test_more_than_five_is_something_broken(self):
        said = "".join(f"FAIL live/x › t{i}: broken\n" for i in range(6)) + "FAIL 6/900\n"
        code, _ = self.retry(said, passes=" ".join(f"t{i}" for i in range(6)))
        self.assertEqual((code, self.calls()), (2, []))

    def test_nothing_failed_nothing_to_do(self):
        code, _ = self.retry("PASS 900/900\n")
        self.assertEqual((code, self.calls()), (2, []))


class RunCallsIt(Case):
    """tests/run hands a whole run's failures to it, and not a filtered, --failed, --shuffle or
    --busy run's, which are looking for exactly these."""

    def test_only_for_a_whole_run(self):
        src = slate.read("tests", "run")
        self.assertIn('tests/lib/retry.py" --out "$OUT"', src)
        cond = src[src.index('if [ "$status" = 1 ] && [ "$retry" = 1 ]'):src.index("rm -f \"$OUT/retry.txt\"")]
        for need in ('[ "$filtered" = 0 ]', '[ "$failed" = 0 ]', '[ -z "$shuffle" ]', '[ -z "$busy" ]',
                     '[ "$updating" = 0 ]', '[ -z "${SLATE_TEST_RETRYING:-}" ]'):
            self.assertIn(need, cond)
        self.assertIn("--no-retry) retry=0", src)
