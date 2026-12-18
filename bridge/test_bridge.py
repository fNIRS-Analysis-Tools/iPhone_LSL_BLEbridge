import asyncio
import unittest
from unittest.mock import AsyncMock, Mock, patch

from bridge import MarkerAssembler, publish_marker, run_bridge
from pylsl import StreamInfo, StreamInlet, StreamOutlet, cf_string, resolve_byprop
from uuid import uuid4


class PublishMarkerTests(unittest.TestCase):
    def test_publishes_received_text_with_callback_timestamp(self):
        outlet = Mock()
        publish_marker(outlet, b"hello world", 42.5)
        outlet.push_sample.assert_called_once_with(
            ["hello world"], timestamp=42.5, pushthrough=True
        )

    def test_rejects_empty_or_invalid_utf8_notifications(self):
        outlet = Mock()
        with self.assertLogs("ble-lsl", level="ERROR") as logs:
            publish_marker(outlet, b"", 42.5)
            publish_marker(outlet, b"\xff", 42.5)
        self.assertEqual(len(logs.records), 2)
        outlet.push_sample.assert_not_called()


class BridgeTests(unittest.IsolatedAsyncioTestCase):
    async def test_notification_publishes_and_disconnect_restarts_scanning(self):
        outlet = Mock()
        client = Mock()

        async def subscribe(_uuid, callback):
            callback(None, bytearray(b"\xa7\x01\x00\x02hello "))
            callback(None, bytearray(b"\xa7\x01\x01\x02world"))
            disconnect(client)

        client.start_notify = subscribe
        client.__aenter__ = AsyncMock(return_value=client)
        client.__aexit__ = AsyncMock(return_value=None)
        disconnect = None

        def make_client(_device, disconnected_callback):
            nonlocal disconnect
            disconnect = disconnected_callback
            return client

        scanner = AsyncMock(side_effect=[[object()], asyncio.CancelledError()])
        with (
            patch("bridge.BleakScanner.discover", scanner),
            patch("bridge.BleakClient", make_client),
            patch("bridge.local_clock", return_value=42.5),
        ):
            with self.assertRaises(asyncio.CancelledError):
                await run_bridge(outlet)
        outlet.push_sample.assert_called_once_with(
            ["hello world"], timestamp=42.5, pushthrough=True
        )
        self.assertEqual(scanner.await_count, 2)


class MarkerAssemblerTests(unittest.TestCase):
    def test_fragmented_utf8_marker_uses_first_frame_timestamp(self):
        assembler = MarkerAssembler()
        self.assertIsNone(assembler.add(b"\xa7\x07\x00\x02caf\xc3", 42.5))
        self.assertEqual(assembler.add(b"\xa7\x07\x01\x02\xa9", 43.0), ("café".encode(), 42.5))

    def test_rejects_missing_frames_and_recovers_on_new_marker(self):
        assembler = MarkerAssembler()
        self.assertIsNone(assembler.add(b"\xa7\x01\x00\x03one", 1.0))
        with self.assertLogs("ble-lsl", level="ERROR"):
            self.assertIsNone(assembler.add(b"\xa7\x01\x02\x03three", 2.0))
        self.assertEqual(assembler.add(b"\xa7\x02\x00\x01ok", 3.0), (b"ok", 3.0))

    def test_rejects_oversize_and_malformed_frames(self):
        assembler = MarkerAssembler()
        with self.assertLogs("ble-lsl", level="ERROR"):
            self.assertIsNone(assembler.add(b"\xa7\x01\x00\x01" + b"x" * 2049, 1.0))
            self.assertIsNone(assembler.add(b"hello world", 1.0))

    def test_incomplete_message_is_not_published_when_new_message_starts(self):
        assembler = MarkerAssembler()
        self.assertIsNone(assembler.add(b"\xa7\x01\x00\x02partial", 1.0))
        with self.assertLogs("ble-lsl", level="WARNING"):
            self.assertEqual(assembler.add(b"\xa7\x02\x00\x01ok", 2.0), (b"ok", 2.0))

    def test_maximum_sized_message_is_accepted(self):
        assembler = MarkerAssembler()
        self.assertEqual(
            assembler.add(b"\xa7\x01\x00\x01" + b"x" * 2048, 1.0),
            (b"x" * 2048, 1.0),
        )


class LSLIntegrationTests(unittest.TestCase):
    def test_marker_reaches_local_lsl_inlet(self):
        name = f"ble-test-{uuid4()}"
        outlet = StreamOutlet(StreamInfo(name, "Markers", 1, 0, cf_string, name))
        streams = resolve_byprop("name", name, timeout=5.0)
        self.assertEqual(len(streams), 1)
        inlet = StreamInlet(streams[0])
        inlet.open_stream(timeout=5.0)
        self.assertTrue(outlet.wait_for_consumers(timeout=5.0))
        publish_marker(outlet, b"hello world", 42.5)
        sample, timestamp = inlet.pull_sample(timeout=5.0)
        self.assertEqual(sample, ["hello world"])
        self.assertAlmostEqual(timestamp, 42.5)
        inlet.close_stream()


if __name__ == "__main__":
    unittest.main()
