#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Offline test entry for react/zcu102 (stdlib unittest only).

Usage:
    python run_tests.py            # discover tests/ and run, exit code = result
    python run_tests.py -v         # verbose

Exit code 0 = all tests passed/skipped-with-reason, 1 = failures.
NOTE: tests/test_e2e_offline.py needs the sibling modules env.py and llm.py
(built in parallel); until they are delivered it reports a skip with a loud
message. Protocol fidelity tests (test_protocol.py) run standalone.
"""

import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)


def main(argv=None):
    argv = argv if argv is not None else sys.argv[1:]
    verbosity = 2 if "-v" in argv or "--verbose" in argv else 1
    loader = unittest.TestLoader()
    suite = loader.discover(os.path.join(HERE, "tests"), pattern="test_*.py",
                            top_level_dir=os.path.join(HERE, "tests"))
    runner = unittest.TextTestRunner(verbosity=verbosity)
    result = runner.run(suite)
    print()
    print("ran=%d failures=%d errors=%d skipped=%d" % (
        result.testsRun, len(result.failures), len(result.errors),
        len(result.skipped)))
    if result.skipped:
        for case, reason in result.skipped:
            print("SKIPPED %s: %s" % (case, reason))
    return 0 if result.wasSuccessful() else 1


if __name__ == "__main__":
    sys.exit(main())
