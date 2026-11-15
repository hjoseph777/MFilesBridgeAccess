"""Offline tests for mcp/server.py. No vault access: the child process is mocked.

Run: python -I mcp\\test_server.py
"""

from __future__ import annotations

import ast
import asyncio
import json
import subprocess
import sys
import tempfile
import unittest
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import server  # noqa: E402

USER = "TESTDOMAIN\\harry"
VAULT_GUID = "{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}"


class FakeChild:
    def __init__(self, stdout: bytes = b'{"ok": true, "errors": [], "warnings": []}', returncode: int = 0) -> None:
        self.calls: list[tuple[list[str], int]] = []
        self.stdout = stdout
        self.returncode = returncode

    def __call__(self, args: list[str], timeout: int) -> subprocess.CompletedProcess[bytes]:
        self.calls.append((args, timeout))
        return subprocess.CompletedProcess(args, self.returncode, self.stdout, b"")


class ServerTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        root = Path(self.temp.name).resolve()
        self.root = root
        for folder in ("blueprints", "local/plans", "local/applied", "local/approvals", "scripts"):
            (root / folder).mkdir(parents=True)
        self.child = FakeChild()
        self.patches = [
            mock.patch.object(server, "REPO_ROOT", root),
            mock.patch.object(server, "PLAN_DIR", root / "local" / "plans"),
            mock.patch.object(server, "JOURNAL_DIR", root / "local" / "applied"),
            mock.patch.object(server, "APPROVAL_DIR", root / "local" / "approvals"),
            mock.patch.object(server, "BLUEPRINT_ROOTS", (root / "blueprints", root / "local")),
            mock.patch.object(server, "_run_child", self.child),
            mock.patch.object(server, "_current_user", lambda: USER),
            mock.patch.object(server, "_pwsh_path", lambda: "pwsh.exe"),
            mock.patch.dict(server.os.environ, {"BRIDGE_WRITES_ENABLED": "1"}),
        ]
        for patch in self.patches:
            patch.start()
        self.plan_id = str(uuid.uuid4())
        (root / "local" / "plans" / f"{self.plan_id}.json").write_text(json.dumps({"planId": self.plan_id, "fingerprint": "fp1"}), encoding="utf-8")
        self.blueprint = root / "blueprints" / "bp.json"
        self.blueprint.write_text("{}", encoding="utf-8")

    def tearDown(self) -> None:
        for patch in reversed(self.patches):
            patch.stop()
        self.temp.cleanup()

    def write_approval(self, action: str = "apply", name: str | None = None, **override: object) -> str:
        now = datetime.now(timezone.utc)
        data: dict[str, object] = {"approvalId": str(uuid.uuid4()), "planId": self.plan_id, "action": action,
                                   "vaultName": "testVault", "vaultGuid": VAULT_GUID}
        if action == "apply":
            data["planFingerprint"] = "fp1"
        else:
            journal = self.root / "local" / "applied" / f"{self.plan_id}.json"
            if not journal.exists():
                journal.write_text('{"status": "complete"}', encoding="utf-8")
            data["journalId"] = self.plan_id
            data["journalSha256"] = server._sha256(journal)
        data.update({"approvedBy": USER, "approvedAt": (now - timedelta(minutes=1)).isoformat(),
                     "expiresAt": (now + timedelta(minutes=14)).isoformat(), "used": False})
        data.update(override)
        path = self.root / "local" / "approvals" / (name or f"{self.plan_id}.{action}.json")
        path.write_text(json.dumps(data), encoding="utf-8")
        return str(path)

    def assert_refused(self, result: dict, code: str) -> None:
        self.assertFalse(result["ok"])
        self.assertFalse(result["childStarted"])
        self.assertIn(code, [e["code"] for e in result["errors"]])
        self.assertEqual(self.child.calls, [])

    # Tool list and descriptions.
    def test_tool_list(self) -> None:
        tools = asyncio.run(server.mcp.list_tools())
        names = {tool.name for tool in tools}
        self.assertEqual(names, {"bridge_status", "vault_status", "bridge_check", "bridge_plan", "bridge_apply", "bridge_readback", "bridge_rollback"})
        for tool in tools:
            if tool.name in {"bridge_plan", "bridge_apply", "bridge_rollback"}:
                self.assertIn("a person must run scripts\\bridge-approve.ps1 in a console first", (tool.description or "").lower())

    # Path restriction.
    def test_blueprint_path_restriction(self) -> None:
        outside = Path(tempfile.gettempdir()) / f"outside-{uuid.uuid4()}.json"
        outside.write_text("{}", encoding="utf-8")
        try:
            for bad in ("blueprints/../scripts/x.json", "..\\x.json", str(outside), "scripts\\x.json", "", "local/approvals/a.json",
                        "blueprints/bp.txt", "blueprints/missing.json"):
                with self.subTest(path=bad):
                    self.assert_refused(server.bridge_check(bad), "E_SCHEMA")
                    self.assert_refused(server.bridge_plan(bad), "E_SCHEMA")
        finally:
            outside.unlink()
        server.bridge_check("blueprints/bp.json")
        args = self.child.calls[0][0]
        self.assertEqual(args[args.index("-BlueprintPath") + 1], str(self.blueprint))

    # plan_id validation.
    def test_plan_id_validation(self) -> None:
        for bad in ("abc", "1; Remove-Item x", self.plan_id + " -Apply", "", None, 5, "-Apply"):
            with self.subTest(plan_id=bad):
                self.assert_refused(server.bridge_apply(bad), "E_SCHEMA")  # type: ignore[arg-type]
                self.assert_refused(server.bridge_readback(bad), "E_SCHEMA")  # type: ignore[arg-type]
                self.assert_refused(server.bridge_rollback(bad), "E_SCHEMA")  # type: ignore[arg-type]

    # Dry run without approval; writes need the flag and a valid approval.
    def test_apply_without_approval_is_dry_run(self) -> None:
        server.bridge_apply(self.plan_id)
        server.bridge_rollback(self.plan_id)
        for args, _ in self.child.calls:
            self.assertNotIn("-Apply", args)
            self.assertNotIn("-ApprovalFile", args)
        self.assertEqual(self.child.calls[0][0][-3:], ["-PlanId", self.plan_id, "-Json"])
        self.assertEqual(self.child.calls[1][0][-3:], ["-Rollback", self.plan_id, "-Json"])

    def test_writes_disabled_refused(self) -> None:
        approval = self.write_approval()
        with mock.patch.dict(server.os.environ, {}, clear=True):
            self.assert_refused(server.bridge_apply(self.plan_id, approval), "E_NOT_APPROVED")
            self.assert_refused(server.bridge_rollback(self.plan_id, self.write_approval("rollback")), "E_NOT_APPROVED")
        with mock.patch.dict(server.os.environ, {"BRIDGE_WRITES_ENABLED": "true"}):
            self.assert_refused(server.bridge_apply(self.plan_id, approval), "E_NOT_APPROVED")

    def test_approval_refusals(self) -> None:
        now = datetime.now(timezone.utc)
        cases = {
            "missing": lambda: str(self.root / "local" / "approvals" / f"{self.plan_id}.apply.json"),
            "expired": lambda: self.write_approval(approvedAt=(now - timedelta(minutes=20)).isoformat(), expiresAt=(now - timedelta(minutes=5)).isoformat()),
            "window over 15 minutes": lambda: self.write_approval(expiresAt=(now + timedelta(minutes=60)).isoformat()),
            "used": lambda: self.write_approval(used=True),
            "wrong plan": lambda: self.write_approval(planId=str(uuid.uuid4())),
            "wrong action": lambda: self.write_approval(action="rollback", name=f"{self.plan_id}.apply.json"),
            "wrong user": lambda: self.write_approval(approvedBy="TESTDOMAIN\\other"),
            "wrong fingerprint": lambda: self.write_approval(planFingerprint="fp2"),
            "outside approvals": lambda: str(self.blueprint),
            "dotdot": lambda: f"local/approvals/../approvals/{self.plan_id}.apply.json",
            "not json": lambda: (self.root / "local" / "approvals" / f"{self.plan_id}.apply.json").write_text("x") and str(self.root / "local" / "approvals" / f"{self.plan_id}.apply.json"),
        }
        for label, make in cases.items():
            with self.subTest(case=label):
                for file in (self.root / "local" / "approvals").glob("*"):
                    file.unlink()
                self.assert_refused(server.bridge_apply(self.plan_id, make()), "E_NOT_APPROVED")
        approval = self.write_approval(vaultName="CONFORMITY_3.05")
        self.assert_refused(server.bridge_apply(self.plan_id, approval), "E_VAULT_NOT_ALLOWED")
        approval = self.write_approval()
        data = json.loads(Path(approval).read_text(encoding="utf-8"))
        (self.root / "local" / "approvals" / f"{self.plan_id}.apply.{data['approvalId']}.used").write_text("")
        self.assert_refused(server.bridge_apply(self.plan_id, approval), "E_NOT_APPROVED")

    def test_rollback_approval_bound_to_journal(self) -> None:
        approval = self.write_approval("rollback")
        (self.root / "local" / "applied" / f"{self.plan_id}.json").write_text('{"status": "changed"}', encoding="utf-8")
        self.assert_refused(server.bridge_rollback(self.plan_id, approval), "E_NOT_APPROVED")

    def test_approval_symlink_refused(self) -> None:
        target = self.write_approval(name=f"{self.plan_id}.target.json")
        link = self.root / "local" / "approvals" / f"{self.plan_id}.apply.json"
        try:
            link.symlink_to(target)
        except OSError as error:
            self.skipTest(f"symbolic-link creation unavailable: {error}")
        self.assert_refused(server.bridge_apply(self.plan_id, str(link)), "E_NOT_APPROVED")

    def test_approval_symlink_type_refused(self) -> None:
        approval = self.write_approval()
        with mock.patch.object(Path, "is_symlink", return_value=True), \
                mock.patch.object(Path, "is_junction", return_value=False):
            self.assert_refused(server.bridge_apply(self.plan_id, approval), "E_NOT_APPROVED")

    def test_rollback_junction_refused(self) -> None:
        approval = self.write_approval("rollback")
        with mock.patch.object(Path, "is_symlink", return_value=False), \
                mock.patch.object(Path, "is_junction", return_value=True):
            self.assert_refused(server.bridge_rollback(self.plan_id, approval), "E_NOT_APPROVED")

    def test_valid_approval_passes_apply_and_file(self) -> None:
        approval = self.write_approval()
        server.bridge_apply(self.plan_id, approval)
        args = self.child.calls[0][0]
        self.assertEqual(args[-6:], ["-PlanId", self.plan_id, "-Apply", "-ApprovalFile", approval, "-Json"])
        rollback = self.write_approval("rollback")
        server.bridge_rollback(self.plan_id, rollback)
        self.assertEqual(self.child.calls[1][0][-6:], ["-Rollback", self.plan_id, "-Apply", "-ApprovalFile", rollback, "-Json"])

    # Hardening: an unexpected exception never escapes a tool, and a child that cannot start is reported.
    def test_tool_exception_is_contained(self) -> None:
        with mock.patch.object(server, "_run_child", side_effect=RuntimeError("boom")):
            result = server.vault_status()
        self.assertFalse(result["ok"])
        self.assertEqual(result["errors"][0]["code"], "E_API")
        self.assertNotIn("boom", json.dumps(result))

    def test_child_start_failure_reported(self) -> None:
        with mock.patch.object(server, "_run_child", side_effect=OSError("no pwsh")):
            result = server.bridge_check("blueprints/bp.json")
        self.assertFalse(result["ok"])
        self.assertFalse(result["childStarted"])
        self.assertEqual(result["errors"][0]["code"], "E_API")

    # No shell string.
    def test_never_builds_a_shell_string(self) -> None:
        tree = ast.parse((HERE / "server.py").read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            if isinstance(node, ast.Call):
                name = ast.unparse(node.func)
                self.assertNotIn(name, {"os.system", "os.popen", "subprocess.Popen", "subprocess.call", "subprocess.check_output"})
                for keyword in node.keywords:
                    if keyword.arg == "shell":
                        self.assertIsInstance(keyword.value, ast.Constant)
                        self.assertIs(keyword.value.value, False)
        original = self.patches[5]
        original.stop()
        try:
            with mock.patch.object(server.subprocess, "run") as run:
                run.return_value = subprocess.CompletedProcess([], 0, b'{"ok": true}', b"")
                server.bridge_apply(self.plan_id)
                args, kwargs = run.call_args
                self.assertIsInstance(args[0], list)
                self.assertTrue(all(isinstance(a, str) for a in args[0]))
                self.assertIs(kwargs["shell"], False)
                self.assertIs(kwargs["stdin"], subprocess.DEVNULL)
                self.assertEqual(args[0][1:4], ["-NoProfile", "-NonInteractive", "-File"])
        finally:
            original.start()

    def test_argument_whitelist(self) -> None:
        for bad in (["-Command", "x"], ["x"], ["-PlanId", self.plan_id, "extra"], ["-ExecutionPolicy", "Bypass"]):
            with self.subTest(args=bad):
                with self.assertRaises(server.ToolInputError):
                    server._build_args("apply", bad)

    # Output and item caps, timeout.
    def test_output_cap(self) -> None:
        self.child.stdout = b'{"ok": true, "items": [' + b",".join([b'"x"'] * 10) + b"]" + b" " * (server.OUTPUT_CAP + 10) + b"}"
        result = server.bridge_apply(self.plan_id)
        self.assertTrue(result["outputTruncated"])
        self.assertFalse(result["ok"])
        self.assertLessEqual(len(result["rawOutput"]), server.TEXT_CAP)

    def test_utf8_child_output_and_invalid_bytes(self) -> None:
        name = "Societe \u00e9 \u00e7 \u00e8"
        self.child.stdout = json.dumps({"ok": True, "name": name}, ensure_ascii=False).encode("utf-8")
        result = server.bridge_plan("blueprints/bp.json")
        self.assertTrue(result["ok"])
        self.assertEqual(result["name"], name)

        self.child.stdout = b"\xff"
        result = server.bridge_plan("blueprints/bp.json")
        self.assertFalse(result["ok"])
        self.assertEqual(result["errors"][0]["code"], "E_API")
        self.assertIn("\ufffd", result["rawOutput"])

    def test_item_cap(self) -> None:
        self.child.stdout = json.dumps({"ok": True, "items": [{"n": i} for i in range(250)], "errors": [], "warnings": []}).encode()
        result = server.bridge_plan("blueprints/bp.json")
        self.assertEqual(len(result["items"]), server.ITEM_CAP)
        self.assertEqual(result["itemsCount"], 250)
        self.assertTrue(result["itemsTruncated"])

    def test_timeout(self) -> None:
        def slow(args: list[str], timeout: int) -> subprocess.CompletedProcess[bytes]:
            raise subprocess.TimeoutExpired(args, timeout)
        with mock.patch.object(server, "_run_child", slow):
            result = server.vault_status()
        self.assertFalse(result["ok"])
        self.assertIn("E_TIMEOUT", [e["code"] for e in result["errors"]])

    def test_nonzero_exit_is_not_ok(self) -> None:
        self.child.stdout = b'{"ok": true, "errors": [], "warnings": []}'
        self.child.returncode = 1
        self.assertFalse(server.bridge_readback(self.plan_id)["ok"])

    def test_bridge_status_reports_writes_enabled(self) -> None:
        with mock.patch.object(server.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, "7.5.0\n", "")):
            self.assertTrue(server.bridge_status()["writesEnabled"])
            with mock.patch.dict(server.os.environ, {}, clear=True):
                self.assertFalse(server.bridge_status()["writesEnabled"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
