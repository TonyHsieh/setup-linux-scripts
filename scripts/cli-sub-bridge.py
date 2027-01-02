#!/usr/bin/env python3
"""
Lightweight OpenAI-compatible HTTP bridge for logged-in subscription CLIs
(Codex / ChatGPT Plus-Pro, Claude Code / Claude Pro-Max, Gemini CLI, Antigravity).

Zero external Python dependencies (stdlib only).
Designed to run as a user systemd service on the control-plane host (bound to
its Tailscale IP) so cp-litellm can fail over from Tier 1 (local GPU) ->
Tier 2 (flat-rate monthly subscriptions) -> Tier 3 (pay-per-token cloud APIs).
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HOST = os.environ.get("SUB_BRIDGE_HOST", "127.0.0.1")
PORT = int(os.environ.get("SUB_BRIDGE_PORT", "8787"))
API_KEY = os.environ.get("CLOUD_SUBSCRIPTION_API_KEY", "").strip()
TIMEOUT_SEC = int(os.environ.get("SUB_BRIDGE_TIMEOUT", "180"))
COOLDOWN_SEC = int(os.environ.get("SUB_BRIDGE_COOLDOWN_SEC", "300"))
WORK_DIR = os.environ.get("SUB_BRIDGE_WORKDIR", os.path.join(tempfile.gettempdir(), "cli-sub-bridge-work"))

# In-memory cooldown map: model -> (expires_at_epoch, last_error_msg)
_COOLDOWN: dict[str, tuple[float, str]] = {}

SUPPORTED_MODELS = ("sub-agy", "sub-codex", "sub-claude")
DEFAULT_ORDER = [
    m.strip()
    for m in os.environ.get("SUB_BRIDGE_ORDER", "sub-agy,sub-codex,sub-claude").split(",")
    if m.strip()
]

# Known auth/quota error substrings that should trigger immediate LiteLLM failover (HTTP 503/429)
AUTH_OR_QUOTA_HINTS = (
    "not logged in",
    "please run /login",
    "please log in",
    "authentication required",
    "unauthorized",
    "rate limit",
    "quota exceeded",
    "usage limit",
    "too many requests",
    "credit balance",
)


def extract_text(content) -> str:
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        parts = []
        for item in content:
            if isinstance(item, dict) and item.get("type") == "text":
                parts.append(str(item.get("text", "")))
            elif isinstance(item, str):
                parts.append(item)
        return "\n".join(p for p in parts if p)
    return str(content) if content is not None else ""


def format_messages(messages: list) -> tuple[str, str]:
    """Split OpenAI messages into (system_prompt, user_prompt)."""
    system_parts = []
    convo_parts = []
    for msg in messages:
        role = str(msg.get("role", "user")).lower()
        text = extract_text(msg.get("content", "")).strip()
        if not text:
            continue
        if role == "system" or role == "developer":
            system_parts.append(text)
        elif role == "assistant":
            convo_parts.append(f"Assistant:\n{text}")
        else:
            convo_parts.append(f"User:\n{text}")

    system_prompt = "\n\n".join(system_parts).strip()
    if len(convo_parts) == 1 and convo_parts[0].startswith("User:\n"):
        user_prompt = convo_parts[0][len("User:\n"):]
    else:
        user_prompt = "\n\n".join(convo_parts).strip()
    return system_prompt, user_prompt


def build_combined_prompt(system_prompt: str, user_prompt: str) -> str:
    if system_prompt:
        return f"System instructions:\n{system_prompt}\n\n{user_prompt}"
    return user_prompt


def find_bin(name: str) -> str | None:
    path = shutil.which(name)
    if path:
        return path
    nix_candidate = os.path.expanduser(f"~/.nix-profile/bin/{name}")
    if os.path.isfile(nix_candidate) and os.access(nix_candidate, os.X_OK):
        return nix_candidate
    return None


def invoke_backend(model: str, system_prompt: str, user_prompt: str) -> tuple[int, str]:
    """Invoke a single CLI backend. Returns (http_status, text_or_error)."""
    os.makedirs(WORK_DIR, exist_ok=True)
    combined = build_combined_prompt(system_prompt, user_prompt)

    env = os.environ.copy()
    # Prevent CLIs from accidentally routing back through global OPENAI_BASE_URL / LiteLLM loops
    for k in ("OPENAI_BASE_URL", "OPENAI_API_BASE", "ANTHROPIC_BASE_URL"):
        env.pop(k, None)

    if model == "sub-claude":
        bin_path = find_bin("claude")
        if not bin_path:
            return 503, "claude CLI not installed"
        cmd = [bin_path, "-p", "--output-format", "text", "--no-session-persistence", "--tools", ""]
        if system_prompt:
            cmd.extend(["--system-prompt", system_prompt])
        stdin_data = user_prompt
    elif model == "sub-codex":
        bin_path = find_bin("codex")
        if not bin_path:
            return 503, "codex CLI not installed"
        out_file = os.path.join(WORK_DIR, f"codex-{uuid.uuid4().hex}.txt")
        cmd = [
            bin_path, "exec",
            "--skip-git-repo-check",
            "--sandbox", "read-only",
            "--output-last-message", out_file,
            "-",
        ]
        try:
            proc = subprocess.run(
                cmd,
                input=combined,
                capture_output=True,
                text=True,
                timeout=TIMEOUT_SEC,
                cwd=WORK_DIR,
                env=env,
            )
            file_text = ""
            if os.path.exists(out_file):
                with open(out_file, "r", encoding="utf-8", errors="replace") as f:
                    file_text = f.read().strip()
                os.remove(out_file)
            output = file_text or proc.stdout.strip()
            err = (proc.stderr or "").strip()
            if proc.returncode != 0 or not output:
                lower = (output + "\n" + err).lower()
                code = 429 if ("rate limit" in lower or "quota" in lower or "too many" in lower) else 503
                return code, f"codex failed (rc={proc.returncode}): {(err or output)[:400]}"
            return 200, output
        except subprocess.TimeoutExpired:
            if os.path.exists(out_file):
                os.remove(out_file)
            return 504, f"codex timed out after {TIMEOUT_SEC}s"
    elif model == "sub-agy":
        bin_path = find_bin("agy")
        if not bin_path:
            return 503, "agy CLI not installed"
        cmd = [bin_path, "-p", combined, "--output-format", "text", "--disable-slash-commands", "--sandbox"]
        stdin_data = ""
    else:
        return 404, f"Unknown model '{model}'. Supported: {', '.join(SUPPORTED_MODELS)}, subscription-default"

    try:
        proc = subprocess.run(
            cmd,
            input=stdin_data if stdin_data else None,
            stdin=None if stdin_data else subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=TIMEOUT_SEC,
            cwd=WORK_DIR,
            env=env,
        )
    except subprocess.TimeoutExpired:
        return 504, f"{model} timed out after {TIMEOUT_SEC}s"

    stdout = (proc.stdout or "").strip()
    stderr = (proc.stderr or "").strip()
    combined_lower = (stdout + "\n" + stderr).lower()

    if proc.returncode != 0 or not stdout or any(h in combined_lower for h in AUTH_OR_QUOTA_HINTS):
        if any(h in combined_lower for h in ("rate limit", "quota", "too many", "usage limit")):
            return 429, f"{model} quota/rate-limited: {(stderr or stdout)[:400]}"
        if proc.returncode != 0 or not stdout or any(h in combined_lower for h in AUTH_OR_QUOTA_HINTS):
            return 503, f"{model} unavailable (rc={proc.returncode}): {(stderr or stdout)[:400]}"

    return 200, stdout


class BridgeHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        sys.stderr.write(f"[cli-sub-bridge] {self.address_string()} - {fmt % args}\n")
        sys.stderr.flush()

    def _send_json(self, status: int, payload: dict):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _check_auth(self) -> bool:
        if not API_KEY:
            return True
        auth = self.headers.get("Authorization", "")
        if auth == f"Bearer {API_KEY}":
            return True
        self._send_json(401, {"error": {"message": "Unauthorized", "type": "authentication_error"}})
        return False

    def do_GET(self):
        if self.path in ("/health", "/healthz"):
            installed = {m: bool(find_bin(m.replace("sub-", ""))) for m in SUPPORTED_MODELS}
            self._send_json(200, {"status": "ok", "installed": installed})
            return

        if self.path in ("/v1/models", "/models"):
            if not self._check_auth():
                return
            now = int(time.time())
            models = [
                {"id": m, "object": "model", "created": now, "owned_by": "cli-sub-bridge"}
                for m in (*SUPPORTED_MODELS, "subscription-default")
            ]
            self._send_json(200, {"object": "list", "data": models})
            return

        self._send_json(404, {"error": {"message": f"Not found: {self.path}", "type": "not_found"}})

    def do_POST(self):
        if self.path not in ("/v1/chat/completions", "/chat/completions"):
            self._send_json(404, {"error": {"message": f"Not found: {self.path}", "type": "not_found"}})
            return

        if not self._check_auth():
            return

        try:
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length)
            body = json.loads(raw.decode("utf-8"))
        except Exception as exc:
            self._send_json(400, {"error": {"message": f"Invalid JSON body: {exc}", "type": "invalid_request_error"}})
            return

        requested_model = str(body.get("model", "subscription-default")).strip()
        if requested_model.startswith("openai/"):
            requested_model = requested_model[len("openai/"):]
        messages = body.get("messages", [])
        stream = bool(body.get("stream", False))

        system_prompt, user_prompt = format_messages(messages)
        if not user_prompt:
            self._send_json(400, {"error": {"message": "No user message content provided", "type": "invalid_request_error"}})
            return

        if requested_model == "subscription-default":
            candidates = DEFAULT_ORDER
        else:
            candidates = [requested_model]

        last_status = 503
        last_err = "No subscription CLI backends available"
        used_model = requested_model
        reply_text = None

        for candidate in candidates:
            now = time.time()
            cd = _COOLDOWN.get(candidate)
            if cd and now < cd[0] and len(candidates) > 1:
                self.log_message("skipping %s (in cooldown %.0fs remaining)", candidate, cd[0] - now)
                last_status, last_err = 503, cd[1]
                continue
            status, result = invoke_backend(candidate, system_prompt, user_prompt)
            if status == 200:
                _COOLDOWN.pop(candidate, None)
                used_model = candidate
                reply_text = result
                break
            if status in (429, 503):
                _COOLDOWN[candidate] = (time.time() + COOLDOWN_SEC, result)
            last_status = status
            last_err = result
            self.log_message("backend %s failed (%d): %s", candidate, status, result)

        if reply_text is None:
            self._send_json(last_status, {"error": {"message": last_err, "type": "service_unavailable"}})
            return

        comp_id = f"chatcmpl-{uuid.uuid4().hex[:24]}"
        created = int(time.time())

        if stream:
            chunk1 = {
                "id": comp_id,
                "object": "chat.completion.chunk",
                "created": created,
                "model": used_model,
                "choices": [{"index": 0, "delta": {"role": "assistant", "content": reply_text}, "finish_reason": None}],
            }
            chunk2 = {
                "id": comp_id,
                "object": "chat.completion.chunk",
                "created": created,
                "model": used_model,
                "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}],
            }
            payload = (
                f"data: {json.dumps(chunk1)}\n\n"
                f"data: {json.dumps(chunk2)}\n\n"
                "data: [DONE]\n\n"
            ).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-cache")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return

        self._send_json(200, {
            "id": comp_id,
            "object": "chat.completion",
            "created": created,
            "model": used_model,
            "choices": [{
                "index": 0,
                "message": {"role": "assistant", "content": reply_text},
                "finish_reason": "stop",
            }],
            "usage": {
                "prompt_tokens": max(1, len(user_prompt) // 4),
                "completion_tokens": max(1, len(reply_text) // 4),
                "total_tokens": max(2, (len(user_prompt) + len(reply_text)) // 4),
            },
        })


def main():
    os.makedirs(WORK_DIR, exist_ok=True)
    server = ThreadingHTTPServer((HOST, PORT), BridgeHandler)
    sys.stderr.write(f"[cli-sub-bridge] Listening on http://{HOST}:{PORT} (order={DEFAULT_ORDER})\n")
    sys.stderr.flush()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
