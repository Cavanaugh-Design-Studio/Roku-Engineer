import json
import unittest
from unittest.mock import MagicMock

from anthropic import APIStatusError

from system.llm_provider import (
    OpenAICompatibleClient,
    anthropic_messages_to_openai,
    anthropic_tools_to_openai,
    parse_openai_chat_response,
    validate_openai_base_url,
)


class LlmProviderTests(unittest.TestCase):
    def test_validate_openai_base_url_enforces_https_or_loopback(self):
        self.assertEqual(validate_openai_base_url("https://api.openai.com/v1/"), "https://api.openai.com/v1")
        self.assertEqual(validate_openai_base_url("https://api.anthropic.com/v1/"), "https://api.anthropic.com/v1")
        self.assertEqual(validate_openai_base_url("http://127.0.0.1:11434/v1/"), "http://127.0.0.1:11434/v1")
        self.assertEqual(validate_openai_base_url("http://localhost:1234/v1"), "http://localhost:1234/v1")
        for unsafe in ("http://192.168.1.42:8060/v1", "http://10.0.0.5/v1", "http://api.openai.com/v1", ""):
            with self.subTest(unsafe=unsafe), self.assertRaises(ValueError):
                validate_openai_base_url(unsafe)

    def test_tool_schema_and_message_roundtrip_conversion(self):
        tools = [
            {
                "name": "validate_roku_project",
                "description": "Validate project",
                "input_schema": {"type": "object", "properties": {"project_dir": {"type": "string"}}, "required": ["project_dir"]},
            }
        ]
        oai_tools = anthropic_tools_to_openai(tools)
        self.assertEqual(oai_tools[0]["type"], "function")
        self.assertEqual(oai_tools[0]["function"]["name"], "validate_roku_project")
        self.assertEqual(oai_tools[0]["function"]["parameters"]["required"], ["project_dir"])

        history = [
            {
                "role": "user",
                "content": [
                    {"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": "abc"}},
                    {"type": "text", "text": "Inspect this screen"},
                ],
            },
            {
                "role": "assistant",
                "content": [
                    {"type": "thinking", "thinking": "private"},
                    {"type": "text", "text": "Checking now."},
                    {"type": "tool_use", "id": "call_1", "name": "validate_roku_project", "input": {"project_dir": "app"}},
                ],
            },
            {
                "role": "user",
                "content": [
                    {"type": "tool_result", "tool_use_id": "call_1", "content": '{"ok":true}', "is_error": False},
                ],
            },
        ]
        oai_msgs = anthropic_messages_to_openai([{"type": "text", "text": "System prompt"}], history)
        self.assertEqual(oai_msgs[0], {"role": "system", "content": "System prompt"})
        self.assertEqual(oai_msgs[1]["content"][0]["image_url"]["url"], "data:image/jpeg;base64,abc")
        self.assertEqual(oai_msgs[2]["role"], "assistant")
        self.assertEqual(oai_msgs[2]["content"], "Checking now.")
        self.assertEqual(json.loads(oai_msgs[2]["tool_calls"][0]["function"]["arguments"]), {"project_dir": "app"})
        self.assertEqual(oai_msgs[3], {"role": "tool", "tool_call_id": "call_1", "content": '{"ok":true}'})

    def test_parse_openai_response_normalizes_text_and_tool_calls(self):
        payload = {
            "choices": [
                {
                    "finish_reason": "tool_calls",
                    "message": {
                        "role": "assistant",
                        "content": "Running check.",
                        "tool_calls": [
                            {
                                "id": "call_99",
                                "type": "function",
                                "function": {"name": "validate_roku_project", "arguments": '{"project_dir":"demo"}'},
                            }
                        ],
                    },
                }
            ],
            "usage": {"prompt_tokens": 120, "completion_tokens": 45},
        }
        res = parse_openai_chat_response(payload)
        self.assertEqual(res.usage.input_tokens, 120)
        self.assertEqual(res.usage.output_tokens, 45)
        dumped = [b.model_dump(exclude_none=True) for b in res.content]
        self.assertEqual(
            dumped,
            [
                {"type": "text", "text": "Running check."},
                {"type": "tool_use", "id": "call_99", "name": "validate_roku_project", "input": {"project_dir": "demo"}},
            ],
        )

    def test_openai_client_absorbs_adaptive_thinking_and_raises_api_status_error_on_429(self):
        session = MagicMock()
        ok_resp = MagicMock()
        ok_resp.status_code = 200
        ok_resp.json.return_value = {
            "choices": [{"finish_reason": "stop", "message": {"role": "assistant", "content": "Hello!"}}],
            "usage": {"prompt_tokens": 10, "completion_tokens": 4},
        }
        session.post.return_value = ok_resp

        client = OpenAICompatibleClient("https://api.anthropic.com/v1/", api_key="test-key", workspace_id="ws_1", session=session)
        out = client.messages.create(
            model="claude-opus-5-6",
            max_tokens=16000,
            thinking={"type": "adaptive"},
            system="You are Yuki.",
            messages=[{"role": "user", "content": "Hi"}],
        )
        self.assertEqual(out.content[0].text, "Hello!")
        sent = session.post.call_args
        self.assertNotIn("thinking", sent.kwargs["json"])
        self.assertEqual(sent.kwargs["headers"]["anthropic-workspace-id"], "ws_1")

        rate_resp = MagicMock()
        rate_resp.status_code = 429
        rate_resp.headers = {"x-request-id": "req_429"}
        session.post.return_value = rate_resp
        with self.assertRaises(APIStatusError) as ctx:
            client.messages.create(model="gpt-5", max_tokens=100, messages=[{"role": "user", "content": "Hi"}])
        self.assertEqual(ctx.exception.status_code, 429)


if __name__ == "__main__":
    unittest.main()
