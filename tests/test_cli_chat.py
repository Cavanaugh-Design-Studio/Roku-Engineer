import asyncio
import copy
import io
import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import AsyncMock, Mock, patch

from system.chat_context import compact_messages, estimate_tokens, ContextLimitError, file_context, transcript
import roku_engineer as cli


class Block(dict):
    def model_dump(self, **kwargs):
        return dict(self)


def reply(*blocks):
    return SimpleNamespace(content=[Block(b) for b in blocks], usage=SimpleNamespace(input_tokens=10, output_tokens=5))


class ContextTests(unittest.TestCase):
    def history(self):
        return [m for i in range(15) for m in (
            {"role": "user", "content": f"Goal {i}: " + "x" * 3000},
            {"role": "assistant", "content": f"Outcome {i}: " + "y" * 3000})]

    def test_small_chat_avoids_summarizer(self):
        history = [{"role": "user", "content": "Hello"}]
        summarizer = Mock(side_effect=AssertionError("Must not call a provider"))
        result, changed = compact_messages(history, 4000, summarizer)
        self.assertFalse(changed)
        self.assertEqual(result, history)
        summarizer.assert_not_called()

    def test_compaction_retains_recent_turns_and_tool_pairs_without_mutation(self):
        history = self.history() + [
            {"role": "user", "content": "Keep the new UI accessible"},
            {"role": "assistant", "content": [{"type": "tool_use", "id": "a", "name": "list_files", "input": {}}]},
            {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "a", "content": "source/main.brs"}]},
        ]
        before = copy.deepcopy(history)
        result, changed = compact_messages(history, 7000, lambda text: "Goal 0; decisions; completed work; pending accessibility review")
        self.assertTrue(changed)
        self.assertEqual(result[-3:], history[-3:])
        self.assertEqual(history, before)
        self.assertIn("Goal 0", result[0]["content"])
        self.assertLess(estimate_tokens(result), 7000)
        result, changed = compact_messages(history, 7000, lambda text: "目標と作業" * 9000)
        self.assertTrue(changed)
        self.assertLessEqual(estimate_tokens(result), 7000)

    def test_provider_failure_uses_explicit_bounded_fallback(self):
        result, changed = compact_messages(self.history(), 6000, Mock(side_effect=RuntimeError("secret provider echo")))
        self.assertTrue(changed)
        self.assertIn("Fallback transcript excerpt", result[0]["content"])
        self.assertNotIn("secret provider echo", str(result))
        self.assertLess(estimate_tokens(result), 6000)

    def test_oversized_latest_turn_is_not_silently_truncated(self):
        with self.assertRaises(ContextLimitError):
            compact_messages([{"role": "user", "content": "x" * 10000}], 1000)

    def test_files_are_included_whole_or_labeled_for_rereading(self):
        result = file_context({"huge.ts": "x" * 9000, "main.brs": "sub Main()\nend sub"}, 300)
        self.assertIn("sub Main()", result)
        self.assertIn("omitted for space", result)
        self.assertNotIn("x" * 100, result)

    def test_summary_input_omits_image_bytes_and_private_thinking(self):
        text = transcript([{"role": "user", "content": [{"type": "image", "source": {"data": "private-image-bytes"}}]},
                           {"role": "assistant", "content": [{"type": "thinking", "thinking": "private-thought"}]}])
        self.assertNotIn("private-image-bytes", text)
        self.assertNotIn("private-thought", text)


class CliTests(unittest.TestCase):
    def setUp(self):
        for name, value in {"conversation_history": [], "conversation_archive": [], "file_contents": {},
                            "use_tts": False, "tts_enabled": False,
                            "context_stats": {"compressions": 0, "estimated_input": 0, "summary_input": 0, "summary_output": 0}}.items():
            patcher = patch.object(cli, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        self.quiet = patch.object(cli, "console", Mock())
        self.quiet.start()
        self.addCleanup(self.quiet.stop)

    def test_voice_aliases_are_exact_normalized_and_do_not_capture_requests(self):
        self.assertIn("Speech enabled", cli.process_voice_command("  ENABLE  SPEECH! ")[1])
        self.assertTrue(cli.use_tts)
        self.assertIn("Speech disabled", cli.process_voice_command("Mute Yuki.")[1])
        self.assertFalse(cli.use_tts)
        self.assertEqual(cli.process_voice_command("Please explain how to mute Yuki in my app"), (True, None))
        self.assertFalse(cli.process_voice_command("Switch to text")[0])
        self.assertIn("compress chat", cli.process_voice_command("Voice help")[1])

    def test_repeat_never_reads_private_thinking_or_tool_inputs(self):
        cli.conversation_archive.extend([{"role": "assistant", "content": [
            {"type": "thinking", "thinking": "private"}, {"type": "text", "text": "Hello Roku"},
            {"type": "tool_use", "input": {"password": "never-speak"}}]}])
        self.assertEqual(cli.process_voice_command("say that again")[1], "Hello Roku")

    def test_voice_input_preserves_case_and_bounds_recording(self):
        recognizer = Mock()
        recognizer.recognize_google.return_value = "Open MyChannel/src/App.tsx"
        with patch.object(cli, "initialize_speech_recognition"), patch.object(cli, "recognizer", recognizer), patch.object(cli, "microphone", unittest.mock.MagicMock()):
            self.assertEqual(asyncio.run(cli.voice_input()), "Open MyChannel/src/App.tsx")
            self.assertEqual(recognizer.listen.call_args.kwargs["phrase_time_limit"], 30)

    def test_missing_microphone_returns_to_text(self):
        with patch.object(cli, "initialize_speech_recognition", side_effect=OSError("No microphone")):
            self.assertIsNone(asyncio.run(cli.voice_input()))

    def test_all_registered_tools_appear_in_runtime_prompt_and_rsg2_dispatch_works(self):
        prompt = cli.update_system_prompt()
        for tool in cli.tools:
            self.assertIn("- " + tool["name"] + ":", prompt)
        with tempfile.TemporaryDirectory() as root:
            result = asyncio.run(cli.execute_tool("generate_rsg2_test_suite", {"project_dir": root}))
            self.assertFalse(result["is_error"])
            self.assertTrue((Path(root) / "src/components/SampleBanner.test.tsx").exists())
        result = asyncio.run(cli.execute_tool("lint_rsg_typescript", {"code": 'import { createSignal } from "solid-js";', "file_path": "App.tsx"}))
        self.assertIn("@roku-sdk/solid", result["content"])
        self.assertIn("rsg2", next(t for t in cli.tools if t["name"] == "create_roku_project")["input_schema"]["properties"]["project_type"]["enum"])
        with patch.object(cli, "execute_code", AsyncMock(return_value=("process", "Device execution required"))) as execute:
            result = asyncio.run(cli.execute_tool("execute_code", {"code": "sub Main()\nend sub"}))
            execute.assert_awaited_once()
            self.assertEqual(result["content"], ("process", "Device execution required"))

    def test_cached_typescript_file_can_be_reread_after_external_change(self):
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / "App.tsx"
            path.write_text("old", encoding="utf-8")
            cli.read_multiple_files(str(path))
            path.write_text("new", encoding="utf-8")
            result = asyncio.run(cli.execute_tool("read_multiple_files", {"paths": [str(path)]}))
            self.assertIn("new", result["content"])

    def test_create_typescript_source_and_reset_clear_transcript_and_context(self):
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / "App.tsx"
            cli.create_files([{"path": str(path), "content": "export const App = () => <group />;"}])
            self.assertTrue(path.exists())
        cli.conversation_archive.append({"role": "user", "content": "old"})
        cli.context_stats["compressions"] = 5
        cli.reset_conversation()
        self.assertEqual(cli.conversation_archive, [])
        self.assertEqual(cli.context_stats["compressions"], 0)
        self.assertEqual(cli.file_contents, {})

    def test_text_prompt_commands_are_handled_locally_instead_of_sent_to_ai(self):
        with patch.object(cli, "display_smart_menu"), patch.object(cli, "get_user_input", AsyncMock(side_effect=["voice help", "compress chat", "context status", "exit"])), patch.object(cli, "chat_with_yuki", AsyncMock()) as chat:
            asyncio.run(cli.main())
        chat.assert_not_awaited()
        with patch.object(cli, "display_smart_menu"), patch.object(cli, "get_user_input", AsyncMock(side_effect=["voice", "exit"])), patch.object(cli, "voice_input", AsyncMock(side_effect=["Enable Speech", "switch to text"])), patch.object(cli, "text_to_speech", AsyncMock()) as speak, patch.object(cli, "chat_with_yuki", AsyncMock()) as chat:
            asyncio.run(cli.main())
            speak.assert_awaited_once_with("Speech enabled.")
            chat.assert_not_awaited()

    def test_summary_request_has_no_tools_and_tracks_usage(self):
        provider = Mock()
        provider.messages.create.return_value = SimpleNamespace(
            content=[SimpleNamespace(type="text", text="Goal and pending work")],
            usage=SimpleNamespace(input_tokens=50, output_tokens=10))
        with patch.object(cli, "client", provider):
            self.assertEqual(cli.summarize_history("old conversation"), "Goal and pending work")
        request = provider.messages.create.call_args.kwargs
        self.assertNotIn("tools", request)
        self.assertEqual(request["model"], cli.TOOLCHECKERMODEL)
        self.assertEqual(cli.context_stats["summary_input"], 50)
        self.assertEqual(cli.context_stats["summary_output"], 10)

    def test_batched_tools_and_followup_calls_have_complete_matching_results(self):
        provider = Mock()
        requests = []
        responses = iter([
            reply({"type": "text", "text": "Inspecting"}, *[{"type": "tool_use", "id": i, "name": "list_files", "input": {}} for i in ("a", "b")]),
            reply({"type": "tool_use", "id": "c", "name": "list_files", "input": {}}),
            reply({"type": "text", "text": "Finished"}),
        ])
        def create(**kwargs):
            requests.append(copy.deepcopy(kwargs))
            return next(responses)
        provider.messages.create.side_effect = create
        with patch.object(cli, "client", provider), patch.object(cli, "execute_tool", AsyncMock(return_value={"content": "ok"})) as tool:
            answer, _ = asyncio.run(cli.chat_with_yuki("Inspect my project"))
        self.assertIn("Finished", answer)
        self.assertEqual(tool.await_count, 3)
        for request, expected in zip(requests[1:], (["a", "b"], ["c"])):
            self.assertEqual([r["tool_use_id"] for r in request["messages"][-1]["content"]], expected)
        self.assertEqual(len(cli.conversation_archive), 6)

    def test_automatic_compression_occurs_before_request_and_save_keeps_original(self):
        cli.conversation_history = ContextTests().history()
        original = copy.deepcopy(cli.conversation_history)
        provider = Mock()
        provider.messages.create.return_value = reply({"type": "text", "text": "Continuing"})
        with patch.object(cli, "client", provider), patch.object(cli, "summarize_history", return_value="Goal 0, agreed decisions and pending work"), patch.object(cli, "context_input_budget", return_value=15000), patch.object(cli, "update_system_prompt", return_value="You are Yuki"):
            asyncio.run(cli.chat_with_yuki("Keep going"))
        sent = provider.messages.create.call_args.kwargs["messages"]
        self.assertIn("Earlier conversation memory", sent[0]["content"])
        self.assertEqual(cli.context_stats["compressions"], 1)
        self.assertEqual(cli.conversation_archive[:len(original)], original)
        with tempfile.TemporaryDirectory() as root, patch.object(cli.os, "getcwd", return_value=root):
            # Redirect only the export's file handle; leave cwd and project state alone.
            with patch("builtins.open", unittest.mock.mock_open()) as output:
                cli.save_chat()
            self.assertIn("Goal 0:", output().write.call_args.args[0])


if __name__ == "__main__":
    unittest.main()
