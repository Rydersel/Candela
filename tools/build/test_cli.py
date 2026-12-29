#!/usr/bin/env python3
"""Test a disposable CLI against a private socket. Never launches or contacts the app."""

import json
import os
from pathlib import Path
import select
import signal
import socketserver
import subprocess
import tempfile
import threading
import unittest
import uuid


ROOT = Path(__file__).resolve().parents[2]
STOP = ["awake", "stop", "--id", "session-1"]


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        args = json.loads(self.rfile.readline())
        self.server.requests.append(args)
        reply = self.server.stop_reply if args == STOP else self.server.reply
        if callable(reply):
            reply = reply()
        if reply is not None:
            data = (json.dumps(reply) + "\n").encode()
            self.wfile.write(data[:2])
            self.wfile.write(data[2:])


class CLITests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory(prefix="candela-cli-", dir="/tmp")
        cls.addClassCleanup(temp.cleanup)
        directory = Path(temp.name)
        cls.cli = directory / "Candela.app/Contents/Helpers/candela"
        cls.cli.parent.mkdir(parents=True)
        cls.skill = cls.cli.parents[1] / "Resources/candela"
        cls.skill.mkdir(parents=True)
        (cls.skill / "SKILL.md").write_text("Test skill\n")
        cls.endpoint = str(directory / "test.sock")
        endpoint = directory / "Endpoint.swift"
        endpoint.write_text('enum AutomationEndpoint { static let path = "' + cls.endpoint + '" }\n')
        subprocess.run(["swiftc", "-swift-version", "6", "-warnings-as-errors", "-o", cls.cli,
                        endpoint, *(ROOT / "CandelaCLI").glob("*.swift")], check=True)
        cls.server = socketserver.UnixStreamServer(cls.endpoint, Handler)
        cls.addClassCleanup(cls.server.server_close)
        thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        thread.start()
        cls.addClassCleanup(cls.server.shutdown)

    def setUp(self):
        self.server.requests = []
        self.server.reply = {"ok": True, "session": {"id": "session-1"}}
        self.server.stop_reply = {"ok": True, "stopped": True}
        home = tempfile.TemporaryDirectory(prefix="candela-test-home-", dir="/tmp")
        self.addCleanup(home.cleanup)
        self.cli_link = Path(home.name) / ".local/bin/candela"
        self.skill_link = Path(home.name) / ".agents/skills/candela"
        self.env = dict(os.environ, HOME=home.name, CFFIXED_USER_HOME=home.name,
                        PATH=str(self.cli_link.parent) + ":/usr/bin:/bin")

    def invoke(self, *arguments, status=0):
        result = subprocess.run([self.cli, *arguments], timeout=5, capture_output=True, text=True, env=self.env)
        self.assertEqual(result.returncode, status, (result.stdout, result.stderr))
        return result

    def test_help_and_invalid_wrapper_are_local(self):
        self.assertIn("awake", json.loads(self.invoke("--json", "--help").stdout)["help"])
        self.invoke("awake", "--", status=2)
        self.invoke("awake", "--key", "existing", "--", "/usr/bin/true", status=2)
        self.invoke("awake", "start", "--name", "x" * 8192, status=2)
        self.assertEqual(self.server.requests, [])

    def test_json_and_human_responses(self):
        self.server.reply = {"ok": True, "available": True, "count": 1}
        self.assertEqual(json.loads(self.invoke("status", "--json").stdout), self.server.reply)
        self.assertEqual(self.invoke("status").stdout, "available: Yes\ncount: 1\n")
        self.assertEqual(self.server.requests, [["status"], ["status"]])

    def test_incomplete_profile_preserves_display_results(self):
        self.server.reply = {
            "ok": False, "error": {"code": "profile_incomplete", "message": "One display failed."},
            "displays": [{"name": "Desk", "state": "applied"}, {"name": "Side", "state": "failed"}],
        }
        result = self.invoke("--json", "profile", "apply", "Late shift", status=1)
        self.assertEqual(json.loads(result.stdout), self.server.reply)
        self.assertEqual(self.server.requests, [["profile", "apply", "Late shift"]])
        self.assertEqual(result.stderr, "")

    def test_profile_preview_returns_without_applying_other_controls_or_retrying(self):
        self.server.reply = {
            "ok": True, "result": "preview_requested", "complete": False,
            "requiresLocalConfirmation": True, "displayID": 7, "preview": {"id": "preview-1", "state": "requested"},
            "displays": [{"name": "Desk", "control": "mode",
                          "target": {"width": 1440, "height": 2560, "pixelWidth": 2880,
                                     "pixelHeight": 5120, "refreshHz": 120, "hiDPI": True}}],
        }
        result = self.invoke("--json", "profile", "apply", "Studio desk")
        self.assertEqual(json.loads(result.stdout), self.server.reply)
        self.assertEqual(self.server.requests, [["profile", "apply", "Studio desk"]])

    def test_doctor_offline_checks_local_links(self):
        self.cli_link.parent.mkdir(parents=True)
        self.cli_link.symlink_to(self.cli)
        self.skill_link.parent.mkdir(parents=True)
        self.skill_link.symlink_to(self.skill.with_name("gone"))
        # Hide only this fixture's socket. The CLI was compiled without the real endpoint.
        socket = Path(self.endpoint)
        moved = socket.with_suffix(".offline")
        socket.rename(moved)
        try:
            result = json.loads(self.invoke("doctor", "--json", status=3).stdout)
        finally:
            moved.rename(socket)
        self.assertEqual(self.server.requests, [])
        self.assertFalse(result["ok"])
        self.assertFalse(result["connected"])
        self.assertTrue(result["onPath"])
        self.assertEqual(result["links"], {"cli": "installed", "skill": "broken"})
        self.assertNotIn("permissions", result)
        self.assertIn("Open Candela", result["error"]["message"])

    def test_doctor_hides_disabled_permissions_and_respects_other_installs(self):
        self.cli_link.parent.mkdir(parents=True)
        self.cli_link.write_text("leave alone")
        self.server.reply = {"ok": True, "appVersion": "1.1", "enabled": False, "helper": "disabled",
                             "permissions": {"awake": True}}
        result = json.loads(self.invoke("--json", "doctor").stdout)
        self.assertTrue(result["connected"])
        self.assertFalse(result["onPath"])
        self.assertEqual(result["links"], {"cli": "other", "skill": "missing"})
        self.assertNotIn("permissions", result)
        self.assertNotIn("helper", str(result["suggestions"]).lower())
        self.assertEqual(self.cli_link.read_text(), "leave alone")

    def test_doctor_detects_a_shadowed_link_and_an_old_app(self):
        self.cli_link.parent.mkdir(parents=True)
        self.cli_link.symlink_to(self.cli)
        other = self.cli_link.parent.parent / "candela"
        other.write_text("#!/bin/sh\nexit 1\n")
        other.chmod(0o755)
        self.env["PATH"] = str(other.parent) + ":" + self.env["PATH"]
        self.server.reply = {"ok": False, "error": {"code": "usage", "message": "Unknown command."}}
        result = json.loads(self.invoke("doctor", "--json", status=1).stdout)
        self.assertTrue(result["connected"])
        self.assertEqual(result["links"]["cli"], "installed")
        self.assertFalse(result["onPath"])
        self.assertIn("PATH", str(result["suggestions"]))
        self.assertEqual(result["error"]["code"], "unsupported")

    def test_doctor_reports_helper_and_permissions(self):
        self.cli_link.parent.mkdir(parents=True)
        self.cli_link.symlink_to(self.cli)
        self.skill_link.parent.mkdir(parents=True)
        self.skill_link.symlink_to(self.skill)
        self.server.reply = {"ok": True, "appVersion": "1.1", "enabled": True,
                             "permissions": {"awake": True, "lidClosed": False}}
        for state in ["ready", "needsSetup", "needsApproval", "needsUpdate", "checking", "unavailable", "unsupported"]:
            with self.subTest(state=state):
                self.server.reply["helper"] = state
                result = json.loads(self.invoke("doctor", "--json").stdout)
                self.assertEqual(result["helper"], state)
                self.assertEqual(result["links"], {"cli": "installed", "skill": "installed"})
                self.assertEqual(result["permissions"], self.server.reply["permissions"])
                if state in ("unsupported", "ready"):
                    self.assertEqual(result["suggestions"], [])
                else:
                    self.assertTrue(result["suggestions"])
        self.server.reply["helper"] = "needsApproval"
        self.assertIn("System Settings", self.invoke("doctor").stdout)
        self.assertEqual(self.server.requests, [["doctor"]] * 8)

    def test_doctor_suggests_updating_only_the_old_bundled_skill_link(self):
        self.server.reply = {"ok": True, "appVersion": "1.1", "enabled": False}
        self.skill_link.mkdir(parents=True)
        old = self.skill_link / "SKILL.md"
        # The old installer stored the bundle URL verbatim. On macOS Foundation
        # keeps /tmp here while Path.resolve() rewrites it to /private/tmp.
        old.symlink_to(self.skill.parent / "SKILL.md")
        result = json.loads(self.invoke("--json", "doctor").stdout)
        self.assertEqual(result["links"]["skill"], "other")
        self.assertIn("Update Skill", str(result["suggestions"]))
        self.assertTrue(old.is_symlink())
        old.unlink()
        old.write_text("Custom instructions")
        result = json.loads(self.invoke("--json", "doctor").stdout)
        self.assertEqual(result["links"]["skill"], "other")
        self.assertNotIn("Update Skill", str(result["suggestions"]))
        self.assertEqual(old.read_text(), "Custom instructions")

    def test_doctor_requires_a_regular_file_inside_the_linked_folder(self):
        self.server.reply = {"ok": True, "appVersion": "1.1", "enabled": False}
        self.skill_link.parent.mkdir(parents=True)
        self.skill_link.symlink_to(self.skill)
        file = self.skill / "SKILL.md"
        moved = file.with_name("original.md")
        file.rename(moved)
        try:
            result = json.loads(self.invoke("--json", "doctor").stdout)
            self.assertEqual(result["links"]["skill"], "broken")
            file.symlink_to(moved)
            result = json.loads(self.invoke("--json", "doctor").stdout)
            self.assertEqual(result["links"]["skill"], "broken")
        finally:
            moved.replace(file)

    def test_refusal_prevents_launch(self):
        self.server.reply = {"ok": False, "error": {"code": "permission_denied", "message": "Denied."}}
        self.assertEqual(json.loads(self.invoke("--json", "status", status=1).stdout), self.server.reply)
        result = self.invoke("awake", "--", "/bin/echo", "started", status=1)
        self.assertEqual(result.stdout, "")
        self.assertIn("Denied", result.stderr)

    def test_broken_connection(self):
        for reply in (None, {"missing": "ok"}, {"ok": 1}):
            self.server.reply = reply
            self.assertFalse(json.loads(self.invoke("status", "--json", status=3).stdout)["ok"])

    def test_wrapper_preserves_command_arguments_and_output(self):
        result = self.invoke("awake", "--max", "8h", "--lid-closed", "--", "printf", "%s", "--json")
        self.assertEqual(result.stdout, "--json")
        start, stop = self.server.requests
        self.assertEqual(start[:-1], ["awake", "start", "--max", "8h", "--lid-closed", "--name", "printf", "--key"])
        self.assertEqual(uuid.UUID(start[-1]).version, 4)
        self.assertEqual(stop, STOP)

    def test_recover_lost_start_and_stop_replies_without_duplicate_command(self):
        starts = iter([None, self.server.reply])
        stops = iter([None, self.server.stop_reply])
        self.server.reply = lambda: next(starts)
        self.server.stop_reply = lambda: next(stops)
        result = self.invoke("awake", "--", "/bin/echo", "once")
        self.assertEqual((result.stdout, result.stderr), ("once\n", ""))
        start, retry, stop, retry_stop = self.server.requests
        self.assertEqual(start[-2], "--key")
        self.assertEqual(retry, start)
        self.assertEqual([stop, retry_stop], [STOP, STOP])

    def test_unconfirmed_hold_does_not_launch(self):
        self.server.reply = None
        result = self.invoke("awake", "--", "/bin/echo", "started", status=3)
        self.assertEqual(result.stdout, "")
        self.assertEqual(len(self.server.requests), 2)
        self.assertEqual(self.server.requests[0], self.server.requests[1])

    def test_cleanup_after_nonzero_exit_or_missing_command(self):
        self.invoke("awake", "--", "/bin/sh", "-c", "exit 42", status=42)
        self.invoke("awake", "--", "/nonexistent/command", status=127)
        self.assertEqual(self.server.requests[1::2], [STOP, STOP])

    def test_signal_forwarding_and_cleanup(self):
        with subprocess.Popen([self.cli, "awake", "--", "/bin/sh", "-c", "echo ready; exec sleep 5"],
                              stdout=subprocess.PIPE) as child:
            self.assertTrue(select.select([child.stdout], [], [], 3)[0])
            self.assertEqual(child.stdout.readline(), b"ready\n")
            child.send_signal(signal.SIGTERM)
            self.assertEqual(child.wait(3), 128 + signal.SIGTERM)
        self.assertEqual(self.server.requests[-1], STOP)

    def test_signaled_child_releases_session(self):
        self.invoke("awake", "--", "/bin/sh", "-c", "kill -KILL $$", status=128 + signal.SIGKILL)
        self.assertEqual(self.server.requests[-1], STOP)

    def test_interrupt_during_start_does_not_launch(self):
        started, proceed = threading.Event(), threading.Event()
        reply = self.server.reply

        def delayed():
            started.set()
            proceed.wait(3)
            return reply

        self.server.reply = delayed
        with subprocess.Popen([self.cli, "awake", "--", "/bin/echo", "started"],
                              stdout=subprocess.PIPE) as child:
            self.assertTrue(started.wait(3))
            child.send_signal(signal.SIGTERM)
            proceed.set()
            self.assertEqual(child.communicate(timeout=3)[0], b"")
            self.assertEqual(child.returncode, 128 + signal.SIGTERM)
        self.assertEqual(self.server.requests[-1], STOP)

    def test_noninteractive_cancellation_reaches_shell_worker(self):
        # An orphaned worker would keep the stdout pipe open after the shell exits.
        with subprocess.Popen([self.cli, "awake", "--", "/bin/sh", "-c", "sleep 5 & echo $!; wait"],
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as child:
            self.assertTrue(select.select([child.stdout], [], [], 3)[0])
            worker = int(child.stdout.readline())
            child.terminate()
            self.assertEqual(child.wait(3), 128 + signal.SIGTERM)
            if not select.select([child.stdout], [], [], 1)[0]:
                os.kill(worker, signal.SIGTERM)
                self.fail("Child of canceled shell still running")
        self.assertEqual(self.server.requests[-1], STOP)

    def test_cleanup_warning_preserves_the_command_status(self):
        self.server.stop_reply = None
        result = self.invoke("awake", "--json", "--", "/bin/sh", "-c", "exit 24", status=24)
        self.assertEqual(json.loads(result.stderr)["error"]["code"], "cleanup_failed")


if __name__ == "__main__":
    unittest.main()
