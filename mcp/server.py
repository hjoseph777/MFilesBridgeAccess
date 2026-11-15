"""MCP server for the M-Files bridge (stdio).

Every tool runs a fixed bridge script in a child pwsh process with an argument list
(never a shell string). Writes need an approval file made by a person with
scripts\\bridge-approve.ps1 in a console, and BRIDGE_WRITES_ENABLED=1 in the server
environment. The tools never create an approval file and never take a typed confirmation.
"""

from __future__ import annotations

import atexit
import ctypes
import faulthandler
import functools
import hashlib
import json
import logging
import logging.handlers
import os
import platform
import shutil
import subprocess
import sys
import threading
import time
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

from mcp.server.mcpserver import MCPServer

SERVER_VERSION = "0.3.0"
LOG_DIR = Path(os.environ.get("LOCALAPPDATA") or Path.home()) / "MFilesBridge" / "logs"
log = logging.getLogger("mfiles-bridge")
_fault_file: Any = None


def _setup_logging() -> None:
    """File log (rotating) plus stderr, never stdout (stdout is the MCP channel). Logs tool names, ids, timings
    and failures only: no arguments that could hold secrets, no child output. Logging must never stop the server."""
    global _fault_file
    log.setLevel(logging.INFO)
    log.propagate = False
    if log.handlers:
        return
    fmt = logging.Formatter("%(asctime)s %(levelname)s pid=%(process)d %(message)s")
    stderr_handler = logging.StreamHandler(sys.stderr)
    stderr_handler.setFormatter(fmt)
    log.addHandler(stderr_handler)
    try:
        LOG_DIR.mkdir(parents=True, exist_ok=True)
        file_handler = logging.handlers.RotatingFileHandler(LOG_DIR / "server.log", maxBytes=1_000_000, backupCount=5, encoding="utf-8")
        file_handler.setFormatter(fmt)
        log.addHandler(file_handler)
        _fault_file = open(LOG_DIR / "fault.log", "a", encoding="utf-8")  # native crashes (segfault, abort) dump here
        faulthandler.enable(file=_fault_file, all_threads=True)
    except OSError as error:
        log.warning("File logging unavailable: %s", error)

    def _excepthook(exc_type: Any, exc: BaseException, tb: Any) -> None:
        log.critical("Uncaught exception", exc_info=(exc_type, exc, tb))

    def _thread_hook(args: Any) -> None:
        log.critical("Uncaught thread exception in %s", getattr(args.thread, "name", "?"),
                     exc_info=(args.exc_type, args.exc_value, args.exc_traceback))

    sys.excepthook = _excepthook
    threading.excepthook = _thread_hook
    atexit.register(lambda: log.info("Server process exiting (pid %s)", os.getpid()))


_setup_logging()
mcp = MCPServer("mfiles-bridge")

REPO_ROOT = Path(__file__).resolve().parent.parent
SCRIPTS_DIR = REPO_ROOT / "scripts"
LOCAL_DIR = REPO_ROOT / "local"
PLAN_DIR = LOCAL_DIR / "plans"
JOURNAL_DIR = LOCAL_DIR / "applied"
APPROVAL_DIR = LOCAL_DIR / "approvals"
BLUEPRINT_ROOTS = (REPO_ROOT / "blueprints", LOCAL_DIR)
SCRIPTS = {
    "check": SCRIPTS_DIR / "bridge-check.ps1",
    "plan": SCRIPTS_DIR / "bridge-plan.ps1",
    "apply": SCRIPTS_DIR / "bridge-apply.ps1",
}
ALLOWED_FLAGS = {"-BlueprintPath", "-Json", "-PlanId", "-Rollback", "-Readback", "-Status", "-Apply", "-ApprovalFile"}
VALUE_FLAGS = {"-BlueprintPath", "-PlanId", "-Rollback", "-Readback", "-ApprovalFile"}
EXPECTED_VAULT_NAME = "testVault"
EXPECTED_VAULT_GUID = uuid.UUID("A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2")
APPROVAL_MINUTES = 15
OUTPUT_CAP = 1_000_000
ITEM_CAP = 200
TEXT_CAP = 4_000
TIMEOUTS = {"status": 120, "check": 120, "plan": 600, "readback": 600, "apply": 1800, "rollback": 1800}
APPROVAL_NOTE = "A person must run scripts\\bridge-approve.ps1 in a console first."


class ToolInputError(ValueError):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


def _pwsh_path() -> str:
    installed = Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "PowerShell" / "7" / "pwsh.exe"
    if installed.is_file():
        return str(installed)
    found = shutil.which("pwsh")
    if not found:
        raise ToolInputError("E_API", "pwsh 7 was not found.")
    return found


def _writes_enabled() -> bool:
    return os.environ.get("BRIDGE_WRITES_ENABLED") == "1"


def _current_user() -> str:
    """DOMAIN\\user of the server process from the Windows token (NameSamCompatible), env as fallback."""
    try:
        secur32 = ctypes.WinDLL("secur32")
        size = ctypes.c_ulong(0)
        secur32.GetUserNameExW(2, None, ctypes.byref(size))
        buffer = ctypes.create_unicode_buffer(size.value + 1)
        if size.value and secur32.GetUserNameExW(2, buffer, ctypes.byref(size)):
            return buffer.value
    except (AttributeError, OSError):
        pass
    return f"{os.environ.get('USERDOMAIN', '')}\\{os.environ.get('USERNAME', '')}"


def _refusal(code: str, message: str, where: str = "input") -> dict[str, Any]:
    return {"ok": False, "childStarted": False, "errors": [{"code": code, "message": message, "where": where}], "warnings": []}


def validate_plan_id(plan_id: Any) -> str:
    if not isinstance(plan_id, str):
        raise ToolInputError("E_SCHEMA", "plan_id must be a GUID string.")
    text = plan_id.strip()
    if len(text) not in (32, 36, 38):
        raise ToolInputError("E_SCHEMA", "plan_id must be a GUID.")
    try:
        return str(uuid.UUID(text))
    except ValueError as error:
        raise ToolInputError("E_SCHEMA", "plan_id must be a GUID.") from error


def _resolve_input_path(value: Any, code: str, label: str) -> Path:
    if not isinstance(value, str) or not value.strip() or "\x00" in value:
        raise ToolInputError(code, f"{label} must be a non-empty path.")
    raw = Path(value.strip())
    if any(part == ".." for part in raw.parts):
        raise ToolInputError(code, f"{label} must not contain '..'.")
    return (raw if raw.is_absolute() else REPO_ROOT / raw).resolve(strict=False)


def validate_blueprint_path(blueprint_path: Any) -> Path:
    candidate = _resolve_input_path(blueprint_path, "E_SCHEMA", "blueprint_path")
    if not any(candidate.is_relative_to(root.resolve(strict=False)) for root in BLUEPRINT_ROOTS):
        raise ToolInputError("E_SCHEMA", "blueprint_path must be under blueprints\\ or local\\ in the repository.")
    if candidate.is_relative_to(APPROVAL_DIR.resolve(strict=False)):
        raise ToolInputError("E_SCHEMA", "blueprint_path must not point into local\\approvals.")
    if candidate.suffix.lower() != ".json":
        raise ToolInputError("E_SCHEMA", "blueprint_path must be a .json file.")
    if not candidate.is_file():
        raise ToolInputError("E_SCHEMA", "blueprint_path was not found.")
    return candidate


def _parse_time(value: Any) -> datetime | None:
    if not isinstance(value, str):
        return None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    return parsed.astimezone(timezone.utc)


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _guid_text(value: Any) -> str:
    try:
        return str(uuid.UUID(str(value)))
    except ValueError:
        return ""


def _is_approval_file_link(path: Path) -> bool:
    return path.is_symlink() or path.is_junction()


def validate_approval_file(approval_file: Any, plan_id: str, action: str) -> Path:
    """Pre-check of an approval file before the child starts; bridge-apply.ps1 checks it again and consumes it."""
    path = _resolve_input_path(approval_file, "E_NOT_APPROVED", "approval_file")
    raw_path = Path(approval_file.strip())
    if not raw_path.is_absolute():
        raw_path = REPO_ROOT / raw_path
    raw_path = Path(os.path.abspath(raw_path))
    if _is_approval_file_link(raw_path):
        raise ToolInputError("E_NOT_APPROVED", "The approval file must not be a link.")
    if path.parent != APPROVAL_DIR.resolve(strict=False):
        raise ToolInputError("E_NOT_APPROVED", "approval_file must be in local\\approvals.")
    if path.name.lower() != f"{plan_id}.{action}.json":
        raise ToolInputError("E_NOT_APPROVED", f"approval_file must be named {plan_id}.{action}.json.")
    if not path.is_file():
        raise ToolInputError("E_NOT_APPROVED", "The approval file was not found. " + APPROVAL_NOTE)
    try:
        data = json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError) as error:
        raise ToolInputError("E_NOT_APPROVED", "The approval file is not valid JSON.") from error
    if not isinstance(data, dict):
        raise ToolInputError("E_NOT_APPROVED", "The approval file is not valid JSON.")
    if _guid_text(data.get("planId", "")) != plan_id:
        raise ToolInputError("E_NOT_APPROVED", "The approval is for another plan.")
    if data.get("action") != action:
        raise ToolInputError("E_NOT_APPROVED", f"The approval is not for {action}.")
    if data.get("vaultName") != EXPECTED_VAULT_NAME or _guid_text(data.get("vaultGuid", "")) != str(EXPECTED_VAULT_GUID):
        raise ToolInputError("E_VAULT_NOT_ALLOWED", f"The approval must name {EXPECTED_VAULT_NAME} with its GUID.")
    if action == "apply":
        try:
            fingerprint = json.loads((PLAN_DIR / f"{plan_id}.json").read_text(encoding="utf-8-sig")).get("fingerprint")
        except (OSError, ValueError, AttributeError) as error:
            raise ToolInputError("E_PLAN_STALE", "The stored plan was not found.") from error
        if not data.get("planFingerprint") or data.get("planFingerprint") != fingerprint:
            raise ToolInputError("E_NOT_APPROVED", "The approved plan fingerprint does not match the stored plan; approve again.")
    else:
        journal = JOURNAL_DIR / f"{plan_id}.json"
        if not journal.is_file():
            raise ToolInputError("E_NOT_APPROVED", "No journal for this plan; nothing to roll back.")
        if data.get("journalId") != plan_id or data.get("journalSha256") != _sha256(journal):
            raise ToolInputError("E_NOT_APPROVED", "The approved journal does not match the current one; approve again.")
    approved_at = _parse_time(data.get("approvedAt"))
    expires_at = _parse_time(data.get("expiresAt"))
    now = datetime.now(timezone.utc)
    if (approved_at is None or expires_at is None or approved_at > now + timedelta(minutes=1)
            or expires_at > approved_at + timedelta(minutes=APPROVAL_MINUTES) or now >= expires_at):
        raise ToolInputError("E_NOT_APPROVED", "The approval has expired or its times are not valid; approve again.")
    approval_id = _guid_text(data.get("approvalId", ""))
    if not approval_id:
        raise ToolInputError("E_NOT_APPROVED", "The approval has no valid approvalId.")
    if data.get("used") is not False or (APPROVAL_DIR / f"{plan_id}.{action}.{approval_id}.used").exists():
        raise ToolInputError("E_NOT_APPROVED", "The approval was already used; approve again.")
    if str(data.get("approvedBy", "")).casefold() != _current_user().casefold():
        raise ToolInputError("E_NOT_APPROVED", "The approval was given by another Windows user.")
    return path


def _run_child(args: list[str], timeout: int) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(args, shell=False, stdin=subprocess.DEVNULL, capture_output=True,
                          cwd=str(REPO_ROOT), timeout=timeout, check=False,
                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))


def _build_args(script: str, arguments: list[str]) -> list[str]:
    for index, value in enumerate(arguments):
        if not isinstance(value, str):
            raise ToolInputError("E_SCHEMA", "Child arguments must be strings.")
        if value.startswith("-"):
            if value not in ALLOWED_FLAGS:
                raise ToolInputError("E_SCHEMA", f"Argument {value} is not allowed.")
        elif index == 0 or arguments[index - 1] not in VALUE_FLAGS:
            raise ToolInputError("E_SCHEMA", "A value without its parameter is not allowed.")
    return [_pwsh_path(), "-NoProfile", "-NonInteractive", "-File", str(SCRIPTS[script]), *arguments]


def _cap_lists(result: dict[str, Any]) -> None:
    for field in ("items", "readback"):
        values = result.get(field)
        if isinstance(values, list):
            result[f"{field}Count"] = len(values)
            if len(values) > ITEM_CAP:
                result[field] = values[:ITEM_CAP]
                result[f"{field}Truncated"] = True


def _run_script(script: str, arguments: list[str], timeout_key: str) -> dict[str, Any]:
    try:
        args = _build_args(script, arguments)
    except ToolInputError as error:
        return _refusal(error.code, error.message)
    try:
        completed = _run_child(args, TIMEOUTS[timeout_key])
    except subprocess.TimeoutExpired:
        message = f"The script did not finish within {TIMEOUTS[timeout_key]} seconds."
        log.error("Child %s timed out after %ss", script, TIMEOUTS[timeout_key])
        return {"ok": False, "childStarted": True, "errors": [{"code": "E_TIMEOUT", "message": message, "where": script}], "warnings": []}
    except (OSError, subprocess.SubprocessError, MemoryError) as error:
        log.exception("Child %s could not run", script)
        return {"ok": False, "childStarted": False, "errors": [{"code": "E_API", "message": f"The script could not be started: {type(error).__name__}.", "where": script}], "warnings": []}
    stdout = completed.stdout or b""
    truncated = len(stdout) > OUTPUT_CAP
    text = stdout[:OUTPUT_CAP].decode("utf-8", errors="replace").strip()
    parsed: Any = None
    if not truncated and text:
        for candidate in (text, text.splitlines()[-1]):
            try:
                parsed = json.loads(candidate)
                break
            except ValueError:
                continue
    if isinstance(parsed, dict):
        result = parsed
        _cap_lists(result)
    else:
        message = "The script output exceeded the size cap." if truncated else "The script returned no JSON result."
        result = {"ok": False, "errors": [{"code": "E_API", "message": message, "where": script}], "warnings": [], "rawOutput": text[:TEXT_CAP]}
        stderr = (completed.stderr or b"")[:TEXT_CAP].decode("utf-8", errors="replace").strip()
        if stderr:
            result["stderr"] = stderr
    result["exitCode"] = completed.returncode
    result["childStarted"] = True
    result["outputTruncated"] = truncated
    if completed.returncode != 0:
        result["ok"] = False
    return result


def _write_or_dry_run(action: str, plan_id: Any, approval_file: Any) -> dict[str, Any]:
    try:
        plan_guid = validate_plan_id(plan_id)
    except ToolInputError as error:
        return _refusal(error.code, error.message)
    mode_flag = "-PlanId" if action == "apply" else "-Rollback"
    if approval_file is None:
        result = _run_script("apply", [mode_flag, plan_guid, "-Json"], action)
        result["approvalNote"] = APPROVAL_NOTE
        return result
    if not _writes_enabled():
        return _refusal("E_NOT_APPROVED", "Writes are disabled: BRIDGE_WRITES_ENABLED is not 1 in the server environment.", "server")
    try:
        path = validate_approval_file(approval_file, plan_guid, action)
    except ToolInputError as error:
        return _refusal(error.code, error.message, "approval")
    return _run_script("apply", [mode_flag, plan_guid, "-Apply", "-ApprovalFile", str(path), "-Json"], action)


def _guarded(func: Any) -> Any:
    """Last line of defence: log every call and turn any unexpected exception into a structured error,
    so one bad call can never take the server process down."""
    @functools.wraps(func)
    def wrapper(*args: Any, **kwargs: Any) -> dict[str, Any]:
        started = time.monotonic()
        log.info("tool %s start", func.__name__)
        try:
            result = func(*args, **kwargs)
        except Exception as error:  # noqa: BLE001 - deliberate catch-all at the tool boundary
            log.exception("tool %s failed after %.1fs", func.__name__, time.monotonic() - started)
            return {"ok": False, "childStarted": False, "warnings": [],
                    "errors": [{"code": "E_API", "message": f"Internal error: {type(error).__name__}. See server.log.", "where": func.__name__}]}
        ok = result.get("ok") if isinstance(result, dict) else None
        log.info("tool %s done ok=%s in %.1fs", func.__name__, ok, time.monotonic() - started)
        return result
    return wrapper


@mcp.tool()
@_guarded
def bridge_status() -> dict[str, Any]:
    """Report the local bridge environment without connecting to M-Files, including writesEnabled."""
    try:
        version = subprocess.run([_pwsh_path(), "-NoProfile", "-NonInteractive", "-Command", "$PSVersionTable.PSVersion.ToString()"],
                                 shell=False, stdin=subprocess.DEVNULL, capture_output=True, check=True, text=True, timeout=30).stdout.strip()
    except (OSError, subprocess.SubprocessError, ToolInputError):
        version = ""
    return {
        "ok": bool(version),
        "serverVersion": SERVER_VERSION,
        "pythonVersion": platform.python_version(),
        "pwshVersion": version,
        "repoRoot": str(REPO_ROOT),
        "writesEnabled": _writes_enabled(),
        "approvalNote": APPROVAL_NOTE,
    }


@mcp.tool()
@_guarded
def vault_status() -> dict[str, Any]:
    """Read-only counts for testVault: value lists, object types, properties, classes, workflows, metadata version. Never writes."""
    result = _run_script("apply", ["-Status", "-Json"], "status")
    counts = result.get("counts") if isinstance(result.get("counts"), dict) else {}
    return {"ok": bool(result.get("ok")), "vault": result.get("vault", ""), "bridgeVersion": result.get("bridgeVersion", ""),
            "counts": counts.get("now"), "errors": result.get("errors", []), "warnings": result.get("warnings", []),
            "exitCode": result.get("exitCode"), "childStarted": result.get("childStarted", False)}


@mcp.tool()
@_guarded
def bridge_check(blueprint_path: str) -> dict[str, Any]:
    """Offline blueprint check (no vault access). blueprint_path must be a .json file under blueprints\\ or local\\."""
    try:
        path = validate_blueprint_path(blueprint_path)
    except ToolInputError as error:
        return _refusal(error.code, error.message)
    return _run_script("check", ["-BlueprintPath", str(path)], "check")


@mcp.tool()
@_guarded
def bridge_plan(blueprint_path: str) -> dict[str, Any]:
    """Read-only plan against testVault. Returns planId, summary (create, reuse, implicit, conflict), fingerprint,
    planPath, warnings, errors and the item list (capped at 200, with itemsCount). Applying the plan needs approval:
    a person must run scripts\\bridge-approve.ps1 in a console first."""
    try:
        path = validate_blueprint_path(blueprint_path)
    except ToolInputError as error:
        return _refusal(error.code, error.message)
    return _run_script("plan", ["-BlueprintPath", str(path), "-Json"], "plan")


@mcp.tool()
@_guarded
def bridge_apply(plan_id: str, approval_file: str | None = None) -> dict[str, Any]:
    """Apply a stored plan to testVault. Without approval_file: dry run only (dryRun true, nothing written).
    With approval_file (local\\approvals\\<planId>.apply.json): writes, only if BRIDGE_WRITES_ENABLED=1 in the
    server environment. A person must run scripts\\bridge-approve.ps1 in a console first. This tool never creates an approval."""
    return _write_or_dry_run("apply", plan_id, approval_file)


@mcp.tool()
@_guarded
def bridge_readback(plan_id: str) -> dict[str, Any]:
    """Read-only readback of every item in the journal of an applied plan."""
    try:
        plan_guid = validate_plan_id(plan_id)
    except ToolInputError as error:
        return _refusal(error.code, error.message)
    return _run_script("apply", ["-Readback", plan_guid, "-Json"], "readback")


@mcp.tool()
@_guarded
def bridge_rollback(plan_id: str, approval_file: str | None = None) -> dict[str, Any]:
    """Roll back what the journal of a plan created. Without approval_file: dry run only (nothing removed).
    With approval_file (local\\approvals\\<planId>.rollback.json): removes, only if BRIDGE_WRITES_ENABLED=1.
    A person must run scripts\\bridge-approve.ps1 in a console first. This tool never creates an approval."""
    return _write_or_dry_run("rollback", plan_id, approval_file)


if __name__ == "__main__":
    log.info("Server %s starting (pid %s, python %s)", SERVER_VERSION, os.getpid(), platform.python_version())
    try:
        mcp.run(transport="stdio")
    except KeyboardInterrupt:
        log.info("Server stopped by interrupt")
    except BaseException:
        log.critical("Server run loop ended with an exception", exc_info=True)
        raise
    else:
        log.info("Server run loop ended normally (client closed the pipe)")
