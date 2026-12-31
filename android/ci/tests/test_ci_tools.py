# ☀️ android/ci の台本の試験。Gradle・仮想端末・本物の Firebase Emulator は使わない。
# 使い方: python3 -m unittest discover -s android/ci/tests -t android/ci/tests
import json
import os
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

CI = Path(__file__).resolve().parents[1]
REPO = CI.parents[1]


def run(name, *args, stdin=None, env=None):
    """台本を別のプロセスで流す（終了コードまで確かめるため）。"""
    return subprocess.run(
        [sys.executable, str(CI / name), *map(str, args)],
        input=stdin, capture_output=True, text=True, encoding="utf-8",
        env={**os.environ, "PYTHONUTF8": "1", **(env or {})}, timeout=60,
    )


class TempCase(unittest.TestCase):
    def setUp(self):
        holder = tempfile.TemporaryDirectory()
        self.addCleanup(holder.cleanup)
        self.dir = Path(holder.name)

    def write(self, name, text):
        path = self.dir / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path


class PlaceholderTest(TempCase):
    def test_makes_demo_config_for_production_package(self):
        out = self.dir / "google-services.json"
        result = run("make-placeholder-google-services.py", out)
        self.assertEqual(0, result.returncode, result.stderr)
        made = json.loads(out.read_text(encoding="utf-8"))
        self.assertEqual("demo-soramoyou", made["project_info"]["project_id"])
        names = [c["client_info"]["android_client_info"]["package_name"] for c in made["client"]]
        self.assertEqual(["com.yoshidometoru.soramoyou"], names)

    def test_never_overwrites_existing_file(self):
        out = self.write("google-services.json", "本物のつもり")
        result = run("make-placeholder-google-services.py", out)
        self.assertNotEqual(0, result.returncode)
        self.assertEqual("本物のつもり", out.read_text(encoding="utf-8"))

    def test_stops_when_source_is_not_demo(self):
        source = self.write("source.json", json.dumps({"project_info": {"project_id": "real-project"}, "client": []}))
        out = self.dir / "google-services.json"
        result = run("make-placeholder-google-services.py", out, "--source", source)
        self.assertNotEqual(0, result.returncode)
        self.assertFalse(out.exists())


class VersionTest(TempCase):
    def check(self, base, head):
        return run("check-version.py", self.write("base.kts", base), self.write("head.kts", head))

    @staticmethod
    def script(code, name="1.1.0"):
        return f'  // versionCode = 99\n  versionCode = {code}\n  versionName = "{name}"\n  versionNameSuffix = "-x"\n'

    def test_same_and_larger_pass(self):
        self.assertEqual(0, self.check(self.script(5), self.script(5)).returncode)
        self.assertEqual(0, self.check(self.script(9), self.script(10)).returncode)

    def test_smaller_fails(self):
        result = self.check(self.script(10), self.script(9))
        self.assertEqual(1, result.returncode)
        self.assertIn("10", result.stderr)

    def test_unreadable_fails(self):
        self.assertNotEqual(0, self.check(self.script(5), "versionCode = fromEnv()\n").returncode)
        self.assertNotEqual(0, self.check(self.script(5), self.script(5) + self.script(6)).returncode)
        self.assertNotEqual(0, self.check("", self.script(5)).returncode)

    def test_reads_the_real_build_file(self):
        real = REPO / "android/app/build.gradle.kts"
        result = run("check-version.py", real, real)
        self.assertEqual(0, result.returncode, result.stderr)


PASS = '<testcase name="ok" classname="a.B"/>'
SKIP = '<testcase name="later" classname="a.B"><skipped/></testcase>'
FAIL = ('<testcase name="だめ" classname="a.B"><failure message="expected &lt;1&gt; | but\nwas 2">'
        'stack trace line</failure></testcase>')


def suite(*cases):
    return f'<testsuite name="a.B" tests="{len(cases)}">{"".join(cases)}</testsuite>'


class SummarizeTestsTest(TempCase):
    def summarize(self, *args):
        self.summary = self.dir / "summary.md"
        result = run("summarize-tests.py", "--title", "単体テスト", "--summary", self.summary, *args)
        self.text = self.summary.read_text(encoding="utf-8") if self.summary.exists() else ""
        return result

    def test_all_pass(self):
        self.write("x/TEST-a.xml", suite(PASS, PASS, SKIP))
        result = self.summarize("--group", f"app={self.dir}/x")
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertIn("| app | 2 | 0 | 1 |", self.text)
        self.assertIn("a.B.later", self.text)  # 飛ばしたテストの名前も隠さない

    def test_failure_is_listed_with_escaped_reason(self):
        self.write("x/TEST-a.xml", suite(PASS, FAIL))
        self.assertEqual(1, self.summarize("--group", f"app={self.dir}/x").returncode)
        row = next(line for line in self.text.splitlines() if "a.B.だめ" in line)
        self.assertIn("&lt;1&gt; \\| but was 2", row)

    def test_failure_reason_falls_back_to_body(self):
        self.write("x/TEST-a.xml", suite('<testcase name="n" classname="a.B"><error>\nboom happened\nat x</error></testcase>'))
        self.assertEqual(1, self.summarize("--group", f"app={self.dir}/x").returncode)
        self.assertIn("boom happened", self.text)

    def test_assumption_recorded_as_failure_is_a_skip(self):
        # 仮想端末のテストの XML の実物の形
        assumed = ('<testcase name="写真" classname="a.B"><failure>org.junit.AssumptionViolatedException: 無いので飛ばす\n'
                   '\tat org.junit.Assume.assumeTrue(Assume.java:68)</failure></testcase>')
        self.write("x/TEST-a.xml", suite(PASS, assumed))
        self.assertEqual(0, self.summarize("--group", f"app={self.dir}/x").returncode, self.text)
        self.assertIn("| app | 1 | 0 | 1 |", self.text)
        self.assertIn("a.B.写真", self.text)
        # 本文の途中にその名前があるだけの失敗は、失敗のまま
        real = assumed.replace("<failure>", "<failure>java.lang.AssertionError: ")
        self.write("x/TEST-a.xml", suite(PASS, real))
        self.assertEqual(1, self.summarize("--group", f"app={self.dir}/x").returncode)

    def test_zero_tests_fail_per_group(self):
        self.write("x/TEST-a.xml", suite(PASS))
        self.write("y/TEST-b.xml", suite())
        result = self.summarize("--group", f"app={self.dir}/x", "--group", f"contract={self.dir}/y")
        self.assertEqual(1, result.returncode)
        self.assertIn("contract: 実行したテストが 0 件", self.text)

    def test_missing_directory_and_only_skipped_fail(self):
        self.assertEqual(1, self.summarize("--group", f"app={self.dir}/none").returncode)
        self.write("z/TEST-a.xml", suite(SKIP))
        self.assertEqual(1, self.summarize("--group", f"app={self.dir}/z").returncode)

    def test_broken_xml_fails(self):
        self.write("x/TEST-a.xml", suite(PASS))
        self.write("x/TEST-b.xml", "<testsuite><testcase")
        self.assertEqual(1, self.summarize("--group", f"app={self.dir}/x").returncode)
        self.assertIn("TEST-b.xml", self.text)

    def test_count_mismatch_fails(self):
        self.write("x/TEST-a.xml", f'<testsuite tests="3">{PASS}</testsuite>')
        self.assertEqual(1, self.summarize("--group", f"app={self.dir}/x").returncode)
        self.assertIn("件数が合わない", self.text)

    def test_build_failure_is_not_called_a_test_failure(self):
        result = self.summarize("--stage", "ビルド=failure", "--group", f"app={self.dir}/none")
        self.assertEqual(1, result.returncode)
        self.assertIn("止まった段階: ビルド", self.text)
        self.assertNotIn("0 件", self.text)

    def test_failed_stage_with_passing_xml_still_fails(self):
        self.write("x/TEST-a.xml", suite(PASS))
        self.assertEqual(1, self.summarize("--stage", "テスト=failure", "--group", f"app={self.dir}/x").returncode)

    def test_cancelled_stage_fails(self):
        self.write("x/TEST-a.xml", suite(PASS))
        self.assertEqual(1, self.summarize("--stage", "テスト=cancelled", "--group", f"app={self.dir}/x").returncode)

    def test_stages_file_shows_device_did_not_boot(self):
        result = self.summarize(
            "--stage", "ビルド=success", "--stages-file", self.dir / "none.tsv",
            "--expect-stage", "端末の起動", "--expect-stage", "テスト", "--group", f"ui={self.dir}/none")
        self.assertEqual(1, result.returncode)
        self.assertIn("止まった段階: 端末の起動", self.text)
        self.assertIn("| テスト | 流していない |", self.text)

    def test_no_tests_in_the_test_stage_says_so(self):
        # 端末のテストが 0 件だと、台本は段階「テスト」を failure と書く
        result = self.summarize("--stage", "ビルド=success", "--stage", "テスト=failure", "--group", f"ui={self.dir}/none")
        self.assertEqual(1, result.returncode)
        self.assertIn("止まった段階: テスト", self.text)
        self.assertIn("ui: 実行したテストが 0 件", self.text)
        self.assertNotIn("テストの失敗ではない", self.text)

    def test_target_check_failure_does_not_blame_the_rest(self):
        self.write("t/TEST-a.xml", suite(FAIL))
        self.summarize("--stage", "接続先の確認=failure", "--stage", "テスト=skipped",
                       "--group", f"接続先の確認={self.dir}/t", "--group", f"integration={self.dir}/none")
        self.assertIn("a.B.だめ", self.text)
        self.assertNotIn("0 件", self.text)

    def test_skipped_build_means_setup_failed(self):
        result = self.summarize("--stage", "ビルド=skipped", "--stage", "テスト=skipped", "--group", f"app={self.dir}/none")
        self.assertEqual(1, result.returncode)
        self.assertIn("止まった段階: 準備（ビルドの前）", self.text)

    def test_xml_without_testsuite_fails(self):
        self.write("x/TEST-a.xml", suite(PASS))
        self.write("x/TEST-b.xml", "<other/>")
        self.assertEqual(1, self.summarize("--group", f"app={self.dir}/x").returncode)
        self.assertIn("TEST-b.xml", self.text)

    def test_stages_file_order_and_success(self):
        self.write("x/TEST-a.xml", suite(PASS))
        stages = self.write("stages.tsv", "端末の起動\tsuccess\nテスト\tsuccess\n")
        result = self.summarize("--stages-file", stages, "--expect-stage", "端末の起動", "--expect-stage", "テスト",
                                "--group", f"ui={self.dir}/x")
        self.assertEqual(0, result.returncode, self.text)


class SummarizeLintTest(TempCase):
    def summarize(self, xml, *stages):
        path = self.dir / "lint.xml"
        if xml is not None:
            path.write_text(xml, encoding="utf-8")
        summary = self.dir / "summary.md"
        result = run("summarize-lint.py", path, "--summary", summary, *(x for stage in stages for x in ("--stage", stage)))
        return result, summary.read_text(encoding="utf-8")

    def test_counts_and_fails_only_on_errors(self):
        issue = '<issue id="{}" severity="{}" message="m &lt;b&gt;"><location file="/r/android/app/A.kt" line="3"/></issue>'
        warn = issue.format("Old", "Warning")
        result, text = self.summarize(f"<issues>{warn}{warn}</issues>")
        self.assertEqual(0, result.returncode)
        self.assertIn("エラー 0 件・警告 2 件", text)
        result, text = self.summarize(f"<issues>{warn}{issue.format('Bad', 'Error')}{issue.format('Worse', 'Fatal')}</issues>")
        self.assertEqual(1, result.returncode)
        self.assertIn("エラー 2 件・警告 1 件", text)
        self.assertIn("A.kt:3", text)

    def test_missing_or_broken_report_fails(self):
        self.assertEqual(1, self.summarize(None)[0].returncode)
        self.assertEqual(1, self.summarize("<issues>")[0].returncode)
        self.assertEqual(1, self.summarize("<other/>")[0].returncode)


    def test_names_the_stage_that_stopped(self):
        # lint の報告が無いのは結果でしかないので、止まった段階だけを出す
        for stages, name in ((("版の照合=failure", "ビルド=skipped"), "版の照合"), (("版の照合=success", "ビルド=failure"), "ビルド"),
                             (("版の照合=success", "ビルド=skipped"), "準備（ビルドの前）")):
            result, text = self.summarize(None, *stages)
            self.assertEqual(1, result.returncode)
            self.assertIn(f"止まった段階: {name}", text)
            self.assertNotIn("報告を読めない", text)

    def test_build_failure_with_clean_lint_is_not_green(self):
        result, text = self.summarize("<issues/>", "ビルド=failure")
        self.assertEqual(1, result.returncode)
        self.assertIn("止まった段階: ビルド", text)
        self.assertNotIn("✅", text)
        self.assertEqual(0, self.summarize("<issues/>", "ビルド=success")[0].returncode)


FAKE_GRADLEW = '''
import json, os, sys
from pathlib import Path
kind = "target" if any("#" in a for a in sys.argv) else "main"
with open(os.environ["CALLS"], "a") as calls: calls.write(kind + "\\n")
code, xml = json.loads(os.environ["PLAN"])[kind]
if xml:
    out = Path(os.environ["RESULTS"]); out.mkdir(parents=True, exist_ok=True)
    (out / "TEST-a.xml").write_text(xml, encoding="utf-8")
sys.exit(code)
'''


class RunDeviceTestsTest(TempCase):
    def device(self, kind, **plan):
        # Gradle の代わりに、決めた終了コードと XML を返すだけの偽物を使う
        script = self.write("gradlew.py", FAKE_GRADLEW)
        fake = self.write("gradlew", f'#!/bin/bash\nexec "{sys.executable}" "{script}" "$@"\n')
        fake.chmod(0o755)
        result = subprocess.run(
            ["bash", str(CI / "run-device-tests.sh"), kind], capture_output=True, text=True, encoding="utf-8", timeout=60,
            env={**os.environ, "PYTHONUTF8": "1", "GRADLEW": str(fake), "RESULTS": str(self.dir / "results"),
                 "OUT": str(self.dir / "out"), "STAGES_FILE": str(self.dir / "stages.tsv"),
                 "CALLS": str(self.dir / "calls"), "PLAN": json.dumps(plan)})
        self.stages = (self.dir / "stages.tsv").read_text(encoding="utf-8")
        self.calls = (self.dir / "calls").read_text().split()
        return result.returncode

    def test_success(self):
        self.assertEqual(0, self.device("integration", target=[0, suite(PASS)], main=[0, suite(PASS, PASS)]))
        self.assertEqual("接続先の確認\tsuccess\nテスト\tsuccess\n", self.stages)
        self.assertEqual(["target", "main"], self.calls)

    def test_zero_tests_fail_even_if_gradle_succeeds(self):
        self.assertNotEqual(0, self.device("ui", main=[0, None]))
        self.assertEqual("テスト\tfailure\n", self.stages)

    def test_old_results_are_not_counted(self):
        self.write("results/TEST-old.xml", suite(PASS))
        self.assertNotEqual(0, self.device("ui", main=[0, None]))

    def test_gradle_failure_fails_even_if_xml_passes(self):
        self.assertNotEqual(0, self.device("ui", main=[1, suite(PASS)]))
        self.assertEqual("テスト\tfailure\n", self.stages)

    def test_wrong_target_stops_the_rest(self):
        self.assertNotEqual(0, self.device("integration", target=[1, suite(FAIL)], main=[0, suite(PASS)]))
        self.assertEqual(["target"], self.calls)
        self.assertEqual("接続先の確認\tfailure\n", self.stages)


class NeedsDeviceTest(unittest.TestCase):
    def need(self, *paths):
        result = run("needs-device-tests.py", stdin="".join(p + "\0" for p in paths))
        self.assertEqual(0, result.returncode, result.stderr)
        return result.stdout.strip()

    def test_related_changes_need_devices(self):
        for path in ("android/app/A.kt", "firestore.rules", "storage.rules", "firebase.json",
                     ".github/workflows/android-ci.yml"):
            self.assertEqual("true", self.need("README.md", path), path)

    def test_unrelated_changes_do_not(self):
        self.assertEqual("false", self.need("Soramoyou/空.swift", "docs/android-cicd.md", "androidx.txt",
                                            ".github/workflows/security-tests.yml"))

    def test_unknown_falls_to_the_safe_side(self):
        self.assertEqual("true", self.need())


class VerdictTest(unittest.TestCase):
    def verdict(self, device="success", needed="true", **override):
        needs = {name: {"result": "success", "outputs": {}} for name in ("changes", "static", "unit")}
        needs["changes"]["outputs"] = {"device": needed}
        needs |= {name: {"result": device, "outputs": {}} for name in ("device-ui", "device-integration")}
        for name, result in override.items():
            needs[name.replace("_", "-")]["result"] = result
        return run("verdict.py", env={"NEEDS": json.dumps(needs)}).returncode

    def test_success(self):
        self.assertEqual(0, self.verdict())
        self.assertEqual(0, self.verdict(device="skipped", needed="false"))

    def test_unexplained_skip_fails(self):
        self.assertEqual(1, self.verdict(device="skipped", needed="true"))
        self.assertEqual(1, self.verdict(device="skipped", needed=""))
        self.assertEqual(1, self.verdict(unit="skipped", needed="false", device="skipped"))

    def test_failure_and_cancel_fail(self):
        for name in ("changes", "static", "unit", "device_ui", "device_integration"):
            for result in ("failure", "cancelled"):
                self.assertEqual(1, self.verdict(**{name: result}), (name, result))
        self.assertEqual(1, self.verdict(device="failure", needed="false"))

    def test_missing_job_fails(self):
        self.assertEqual(1, run("verdict.py", env={"NEEDS": "{}"}).returncode)


FAKE_SERVER = """
import signal, socket, sys, time
from pathlib import Path
signal.signal(signal.SIGINT, lambda *_: (Path(sys.argv[1]).write_text("stopped"), sys.exit(0)))
keep = []
for port in sys.argv[2:]:
    s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", int(port))); s.listen(); keep.append(s)
while True: time.sleep(0.1)
"""


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class WithFirebaseEmulatorsTest(TempCase):
    def setUp(self):
        super().setUp()
        self.server = self.write("server.py", FAKE_SERVER)
        self.stopped = self.dir / "stopped"
        self.stages = self.dir / "stages.tsv"
        self.ports = [free_port(), free_port()]

    def wrap(self, *command, start=None, ports=None):
        # 起動の台本の代わりに、ポートを開くだけの偽物を使う
        fake = self.write("start.sh", "#!/bin/bash\n" + (
            start or f'"{sys.executable}" "{self.server}" "{self.stopped}" {" ".join(map(str, self.ports))}') + "\n")
        fake.chmod(0o755)
        return subprocess.run(
            ["bash", str(CI / "with-firebase-emulators.sh"), *map(str, command)],
            capture_output=True, text=True, encoding="utf-8", timeout=60,
            env={**os.environ, "FIREBASE_START_SCRIPT": str(fake), "FIREBASE_WAIT_SECONDS": "5",
                 "FIREBASE_PORTS": " ".join(map(str, ports or self.ports)),
                 "FIREBASE_LOG": str(self.dir / "firebase.log"), "STAGES_FILE": str(self.stages)})

    def test_runs_command_after_start_and_stops(self):
        probe = f"import socket; [socket.create_connection(('127.0.0.1', p)) for p in {self.ports}]"
        result = self.wrap(sys.executable, "-c", probe)
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        self.assertEqual("stopped", self.stopped.read_text())
        self.assertIn("Firebase Emulator の起動\tsuccess", self.stages.read_text(encoding="utf-8"))

    def test_keeps_the_emulator_records(self):
        """起動の台本は、止まるときに作業場所ごと記録を消す。その前に、起動のログの隣へ写す。"""
        server = f'"{sys.executable}" "{self.server}" "{self.stopped}" {" ".join(map(str, self.ports))}'
        start = f"""work=$(mktemp -d "$TMPDIR/soramoyou-emulators.XXXXXX"); trap 'rm -r "$work"' EXIT
echo 記録 > "$work/firestore-debug.log"; echo 別 > "$work/rules.txt"; {server}"""
        self.assertEqual(7, self.wrap("bash", "-c", "exit 7", start=start).returncode)
        self.assertEqual("記録\n", (self.dir / "firestore-debug.log").read_text(encoding="utf-8"))
        self.assertFalse((self.dir / "rules.txt").exists())
        self.assertTrue(self.stopped.exists())

    def test_keeps_the_exit_code_and_stops(self):
        self.assertEqual(7, self.wrap("bash", "-c", "exit 7").returncode)
        self.assertTrue(self.stopped.exists())

    def assert_start_failure(self, result):
        self.assertEqual(70, result.returncode, result.stdout + result.stderr)
        self.assertIn("起動の失敗", result.stdout + result.stderr)
        self.assertFalse((self.dir / "ran").exists(), "起動していないのに命令を流した")
        self.assertIn("Firebase Emulator の起動\tfailure", self.stages.read_text(encoding="utf-8"))

    def test_busy_port_is_a_start_failure(self):
        with socket.socket() as busy:
            busy.bind(("127.0.0.1", self.ports[0]))
            busy.listen()
            self.assert_start_failure(self.wrap("touch", self.dir / "ran"))

    def test_early_exit_is_a_start_failure_without_waiting(self):
        began = time.monotonic()
        result = self.wrap("touch", self.dir / "ran", start="echo 壊れた設定; exit 0")
        self.assert_start_failure(result)
        self.assertIn("壊れた設定", result.stdout + result.stderr)
        self.assertLess(time.monotonic() - began, 4)

    def test_port_never_opens_is_a_start_failure(self):
        self.assert_start_failure(self.wrap("touch", self.dir / "ran", ports=[*self.ports, free_port()]))
        self.assertTrue(self.stopped.exists())


if __name__ == "__main__":
    unittest.main()
