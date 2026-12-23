"""Unified LLM provider adapter for Roku Engineer (Native Anthropic + OpenAI-Compatible).

Supports:
1. `LLM_PROVIDER=anthropic` (default): Native `anthropic.Anthropic` Messages API
   with prompt caching and adaptive thinking.
2. `LLM_PROVIDER=openai`: Any OpenAI Chat Completions (`POST <base_url>/chat/completions`)
   compatible endpoint — OpenAI, OpenRouter, Gemini OpenAI endpoint, Ollama, LM Studio,
   vLLM, Groq, Together, LiteLLM, or Anthropic's OpenAI SDK compatibility layer
   (`https://api.anthropic.com/v1/`).

Exposes a `.messages.create(...)` interface returning normalized content blocks
(`text` and `tool_use`) and `usage` (`input_tokens`, `output_tokens`), so all
27 Roku Engineer tools, vision inputs, context compaction, and retry loops work
identically across providers without duplicating tool schemas.
"""
from __future__ import annotations

import ipaddress
import json
import os
from typing import Any
from urllib.parse import urlparse

import httpx
import requests
from anthropic import Anthropic, APIConnectionError, APIStatusError


LOCAL_HOSTS = {"localhost", "127.0.0.1", "::1"}


def is_local_base_url(base_url: str) -> bool:
    try:
        parsed = urlparse(base_url)
        host = (parsed.hostname or "").lower()
        return host in LOCAL_HOSTS
    except Exception:
        return False


def validate_openai_base_url(raw_url: str) -> str:
    """Validate and normalize an OpenAI-compatible base URL.

    Remote endpoints must use `https://`. Plain `http://` is permitted only on
    loopback (`localhost`, `127.0.0.1`, `::1`) for local inference servers such
    as Ollama, LM Studio, or vLLM, preventing accidental LAN/device SSRF.
    """
    value = (raw_url or "").strip()
    if not value:
        raise ValueError("OPENAI_BASE_URL cannot be empty when LLM_PROVIDER=openai.")
    parsed = urlparse(value)
    scheme = (parsed.scheme or "").lower()
    host = (parsed.hostname or "").lower()
    if not host:
        raise ValueError(f"Invalid OPENAI_BASE_URL: {value}")
    if scheme == "https":
        return value.rstrip("/")
    if scheme == "http" and host in LOCAL_HOSTS:
        return value.rstrip("/")
    # Explicitly block private/LAN plain-HTTP targets (e.g. Roku ECP :8060 or metadata IPs)
    try:
        ip = ipaddress.ip_address(host)
        if not ip.is_loopback:
            raise ValueError("Plain HTTP is only allowed for localhost / 127.0.0.1 / ::1 endpoints; use HTTPS for remote providers.")
    except ValueError as exc:
        if "Plain HTTP" in str(exc):
            raise
    raise ValueError("OPENAI_BASE_URL must use https:// (or http://localhost / http://127.0.0.1 for local models).")


class NormalizedBlock:
    """Content block matching `anthropic.types.ContentBlock` attributes + `.model_dump()`."""

    def __init__(
        self,
        block_type: str,
        *,
        text: str | None = None,
        tool_id: str | None = None,
        name: str | None = None,
        tool_input: dict[str, Any] | None = None,
    ):
        self.type = block_type
        if text is not None:
            self.text = text
        if tool_id is not None:
            self.id = tool_id
        if name is not None:
            self.name = name
        if tool_input is not None:
            self.input = tool_input

    def model_dump(self, exclude_none: bool = True) -> dict[str, Any]:
        if self.type == "text":
            return {"type": "text", "text": getattr(self, "text", "")}
        if self.type == "tool_use":
            return {
                "type": "tool_use",
                "id": getattr(self, "id", ""),
                "name": getattr(self, "name", ""),
                "input": getattr(self, "input", {}),
            }
        data = {"type": self.type}
        if not exclude_none or hasattr(self, "text"):
            data["text"] = getattr(self, "text", None)
        return data


class NormalizedUsage:
    def __init__(self, input_tokens: int = 0, output_tokens: int = 0):
        self.input_tokens = int(input_tokens or 0)
        self.output_tokens = int(output_tokens or 0)
        self.cache_creation_input_tokens = 0
        self.cache_read_input_tokens = 0


class NormalizedResponse:
    def __init__(self, content: list[NormalizedBlock], usage: NormalizedUsage, stop_reason: str | None = None):
        self.content = content
        self.usage = usage
        self.stop_reason = stop_reason


def anthropic_tools_to_openai(tools: list[dict[str, Any]] | None) -> list[dict[str, Any]]:
    """Convert canonical `{name, description, input_schema}` tools to OpenAI `function` tools."""
    if not tools:
        return []
    converted: list[dict[str, Any]] = []
    for tool in tools:
        converted.append(
            {
                "type": "function",
                "function": {
                    "name": tool["name"],
                    "description": tool.get("description", ""),
                    "parameters": tool.get("input_schema", {"type": "object", "properties": {}}),
                },
            }
        )
    return converted


def _extract_system_text(system: Any) -> str:
    if isinstance(system, str):
        return system.strip()
    if isinstance(system, list):
        parts = []
        for item in system:
            if isinstance(item, dict) and isinstance(item.get("text"), str):
                parts.append(item["text"])
            elif isinstance(item, str):
                parts.append(item)
        return "\n\n".join(p for p in parts if p).strip()
    return ""


def anthropic_messages_to_openai(system: Any, messages: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Convert canonical Anthropic-shaped history + system prompt to OpenAI Chat Completions messages."""
    out: list[dict[str, Any]] = []
    sys_text = _extract_system_text(system)
    if sys_text:
        out.append({"role": "system", "content": sys_text})

    for msg in messages:
        role = msg.get("role")
        content = msg.get("content")

        if role == "user":
            if isinstance(content, str):
                out.append({"role": "user", "content": content})
                continue
            if isinstance(content, list):
                tool_results = [b for b in content if isinstance(b, dict) and b.get("type") == "tool_result"]
                other_blocks = [b for b in content if not (isinstance(b, dict) and b.get("type") == "tool_result")]
                for tr in tool_results:
                    tr_content = tr.get("content", "")
                    if not isinstance(tr_content, str):
                        tr_content = json.dumps(tr_content, ensure_ascii=False)
                    out.append(
                        {
                            "role": "tool",
                            "tool_call_id": str(tr.get("tool_use_id", "")),
                            "content": tr_content,
                        }
                    )
                if other_blocks:
                    parts: list[dict[str, Any]] = []
                    for block in other_blocks:
                        if not isinstance(block, dict):
                            continue
                        btype = block.get("type")
                        if btype == "text":
                            parts.append({"type": "text", "text": str(block.get("text", ""))})
                        elif btype == "image":
                            src = block.get("source") or {}
                            if src.get("type") == "base64" and src.get("data"):
                                mime = src.get("media_type", "image/jpeg")
                                parts.append(
                                    {
                                        "type": "image_url",
                                        "image_url": {"url": f"data:{mime};base64,{src['data']}"},
                                    }
                                )
                    if parts:
                        out.append({"role": "user", "content": parts})
                continue

        if role == "assistant":
            if isinstance(content, str):
                out.append({"role": "assistant", "content": content})
                continue
            if isinstance(content, list):
                text_parts: list[str] = []
                tool_calls: list[dict[str, Any]] = []
                for block in content:
                    if not isinstance(block, dict):
                        continue
                    btype = block.get("type")
                    if btype == "text" and isinstance(block.get("text"), str):
                        text_parts.append(block["text"])
                    elif btype == "tool_use":
                        raw_input = block.get("input", {})
                        args_json = raw_input if isinstance(raw_input, str) else json.dumps(raw_input, ensure_ascii=False)
                        tool_calls.append(
                            {
                                "id": str(block.get("id", "")),
                                "type": "function",
                                "function": {
                                    "name": str(block.get("name", "")),
                                    "arguments": args_json,
                                },
                            }
                        )
                assistant_msg: dict[str, Any] = {
                    "role": "assistant",
                    "content": "\n".join(text_parts) if text_parts else None,
                }
                if tool_calls:
                    assistant_msg["tool_calls"] = tool_calls
                if assistant_msg["content"] is not None or tool_calls:
                    out.append(assistant_msg)
    return out


def parse_openai_chat_response(payload: dict[str, Any]) -> NormalizedResponse:
    """Convert an OpenAI `/chat/completions` JSON payload into a `NormalizedResponse`."""
    choices = payload.get("choices")
    if not isinstance(choices, list) or not choices:
        raise ValueError("OpenAI-compatible endpoint returned no choices.")
    choice = choices[0] or {}
    message = choice.get("message") or {}
    blocks: list[NormalizedBlock] = []

    raw_content = message.get("content")
    if isinstance(raw_content, str) and raw_content:
        blocks.append(NormalizedBlock("text", text=raw_content))
    elif isinstance(raw_content, list):
        texts = [
            str(part.get("text", ""))
            for part in raw_content
            if isinstance(part, dict) and part.get("type") == "text" and part.get("text")
        ]
        if texts:
            blocks.append(NormalizedBlock("text", text="\n".join(texts)))

    raw_tool_calls = message.get("tool_calls")
    if isinstance(raw_tool_calls, list):
        for idx, tc in enumerate(raw_tool_calls):
            if not isinstance(tc, dict):
                continue
            fn = tc.get("function") or {}
            name = str(fn.get("name") or "")
            if not name:
                continue
            raw_args = fn.get("arguments")
            parsed_args: dict[str, Any] = {}
            if isinstance(raw_args, dict):
                parsed_args = raw_args
            elif isinstance(raw_args, str) and raw_args.strip():
                try:
                    loaded = json.loads(raw_args)
                    parsed_args = loaded if isinstance(loaded, dict) else {"value": loaded}
                except json.JSONDecodeError:
                    parsed_args = {}
            call_id = str(tc.get("id") or f"call_{idx}")
            blocks.append(NormalizedBlock("tool_use", tool_id=call_id, name=name, tool_input=parsed_args))

    usage_raw = payload.get("usage") or {}
    usage = NormalizedUsage(
        input_tokens=usage_raw.get("prompt_tokens", 0),
        output_tokens=usage_raw.get("completion_tokens", 0),
    )
    return NormalizedResponse(content=blocks, usage=usage, stop_reason=choice.get("finish_reason"))


class _OpenAIMessagesNamespace:
    def __init__(self, base_url: str, api_key: str, workspace_id: str | None = None, session: requests.Session | None = None):
        self.base_url = validate_openai_base_url(base_url)
        self.api_key = api_key or ""
        self.workspace_id = (workspace_id or "").strip() or None
        self.session = session or requests.Session()

    def create(
        self,
        *,
        model: str,
        max_tokens: int,
        messages: list[dict[str, Any]],
        system: Any = None,
        tools: list[dict[str, Any]] | None = None,
        tool_choice: dict[str, Any] | str | None = None,
        timeout: float = 90.0,
        **_ignored_provider_kwargs: Any,
    ) -> NormalizedResponse:
        # Note: `_ignored_provider_kwargs` safely absorbs Anthropic-only `thinking={"type": "adaptive"}`
        # and `output_config` kwargs, since Claude's OpenAI compat layer and third-party OpenAI
        # endpoints return 400 on `thinking: {"type": "adaptive"}`.
        url = f"{self.base_url}/chat/completions"
        headers: dict[str, str] = {"Content-Type": "application/json"}
        if self.api_key:
            headers["Authorization"] = f"Bearer {self.api_key}"
        if self.workspace_id:
            headers["anthropic-workspace-id"] = self.workspace_id

        body: dict[str, Any] = {
            "model": model,
            "messages": anthropic_messages_to_openai(system, messages),
            "max_tokens": max_tokens,
        }
        oai_tools = anthropic_tools_to_openai(tools)
        if oai_tools:
            body["tools"] = oai_tools
            # Always prefer "auto" over forced tool choice for broad model compatibility
            # (Claude 4.7+/5.x OpenAI shim returns 400 on "required" for certain models).
            if isinstance(tool_choice, dict):
                tc_type = tool_choice.get("type", "auto")
                body["tool_choice"] = "none" if tc_type == "none" else "auto"
            elif isinstance(tool_choice, str):
                body["tool_choice"] = "none" if tool_choice == "none" else "auto"
            else:
                body["tool_choice"] = "auto"

        try:
            resp = self.session.post(url, headers=headers, json=body, timeout=timeout)
        except requests.RequestException as exc:
            req = httpx.Request("POST", url)
            raise APIConnectionError(message=f"Connection failed to {self.base_url}", request=req) from exc

        if resp.status_code >= 400:
            req_id = resp.headers.get("x-request-id") or resp.headers.get("request-id") or "unavailable"
            httpx_req = httpx.Request("POST", url)
            httpx_resp = httpx.Response(
                status_code=resp.status_code,
                headers={"x-request-id": req_id},
                request=httpx_req,
            )
            raise APIStatusError(
                message=f"OpenAI-compatible request failed (HTTP {resp.status_code}, request-id: {req_id}).",
                response=httpx_resp,
                body=None,
            )

        try:
            payload = resp.json()
        except ValueError as exc:
            raise ValueError("OpenAI-compatible endpoint returned non-JSON response.") from exc
        return parse_openai_chat_response(payload)


class OpenAICompatibleClient:
    """Drop-in client matching `anthropic.Anthropic` `.messages.create(...)` for Roku Engineer."""

    def __init__(self, base_url: str, api_key: str = "", workspace_id: str | None = None, session: requests.Session | None = None):
        self.provider = "openai"
        self.base_url = validate_openai_base_url(base_url)
        self.messages = _OpenAIMessagesNamespace(
            base_url=self.base_url,
            api_key=api_key,
            workspace_id=workspace_id,
            session=session,
        )


def create_llm_client_from_env() -> tuple[Any | None, str, str]:
    """Build `(client, provider, description)` from environment variables.

    Environment variables:
      - `LLM_PROVIDER`: `"anthropic"` (default) or `"openai"` (alias `"openai-compatible"`).
      - `OPENAI_BASE_URL` / `LLM_BASE_URL`: Base URL for `openai` mode (default `https://api.openai.com/v1`).
      - `OPENAI_API_KEY` / `LLM_API_KEY`: API key for `openai` mode (falls back to `ANTHROPIC_API_KEY`
        when `OPENAI_BASE_URL` points to `api.anthropic.com`; optional for `localhost`/`127.0.0.1`).
      - `ANTHROPIC_WORKSPACE_ID`: Optional org workspace header for Claude OpenAI-compat keys.
    """
    raw_provider = (os.getenv("LLM_PROVIDER") or "anthropic").strip().lower()
    provider = "openai" if raw_provider in {"openai", "openai-compatible", "openai_compatible"} else "anthropic"

    if provider == "openai":
        base_url = (os.getenv("OPENAI_BASE_URL") or os.getenv("LLM_BASE_URL") or "https://api.openai.com/v1").strip()
        validated_url = validate_openai_base_url(base_url)
        api_key = (os.getenv("OPENAI_API_KEY") or os.getenv("LLM_API_KEY") or "").strip()
        if not api_key and "api.anthropic.com" in validated_url:
            api_key = (os.getenv("ANTHROPIC_API_KEY") or "").strip()
        if not api_key and not is_local_base_url(validated_url):
            return None, "openai", validated_url
        workspace_id = os.getenv("ANTHROPIC_WORKSPACE_ID")
        return OpenAICompatibleClient(base_url=validated_url, api_key=api_key, workspace_id=workspace_id), "openai", validated_url

    anthropic_key = (os.getenv("ANTHROPIC_API_KEY") or "").strip()
    if not anthropic_key:
        return None, "anthropic", "https://api.anthropic.com"
    return Anthropic(api_key=anthropic_key), "anthropic", "https://api.anthropic.com"
