# iPhone BLE to LSL marker prototype

The iPhone sends configurable study markers over Bluetooth Low Energy to a laptop bridge.
The bridge publishes an LSL string stream named `iPhoneMarkers` (type `Markers`).
The laptop can remain connected to the fNIRS system over Wi-Fi; no hotspot or
iPhone Wi-Fi connection is needed. This has not yet been tested with the actual
iPhone, Mac and fNIRS hardware.

## Set up the iPhone

1. Open `iPhone_LSL_Emulator.xcodeproj` with Xcode 27.2 or newer.
2. Select your iPhone as the run destination. In Signing & Capabilities, select
   your development team and replace the example bundle identifier with a unique
   identifier for your Apple developer account.
3. Build and run the app on the iPhone, and allow Bluetooth access. Keep the app
   visible and the phone unlocked while testing. The simulator cannot validate
   the physical BLE connection.

## Run the bridge on macOS

From this directory, using Python 3.10 or later:

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r bridge/requirements.txt
.venv/bin/python bridge/bridge.py
```

Allow Bluetooth access for the terminal or app running Python if macOS asks.
If macOS denies local network access to the bridge or LSL receiver, allow it in
System Settings > Privacy & Security > Local Network. If `pylsl` cannot load
liblsl on your machine, install the official
[liblsl release](https://github.com/sccn/liblsl/releases) or set `PYLSL_LIB` to
the library path; see the [pylsl installation guide](https://github.com/labstreaminglayer/pylsl#installation).

On the welcome screen, choose **Create or edit profiles**, create a profile,
and add buttons:

- **Marker button:** sends fixed text or shows a field for a message entered during a run.
- **Event Button:** starts a UUID-based block and automatically sends its end after
  the configured duration (positive seconds). Enter a task name and duration.
  The same button cannot be pressed again until its block ends; other buttons remain usable.
- **Event Block Toggle:** manually starts and ends a UUID-based block.

Event classes use the buttons' display names. Save the profile, then choose **Run a study** and select it.
Swipe left on a profile or button to delete it; deleting a profile requires
confirmation. Profiles are stored locally on the phone.

Keep the bridge running. It creates the LSL outlet immediately and scans for
the iPhone; after a disconnect it attempts to reconnect. Run only one bridge
and keep only one copy of the iPhone app advertising. Once the bridge says
`Subscribed` and the phone says `Bridge subscribed`, connect an LSL receiver
such as LabRecorder to `iPhoneMarkers`, start recording, and press the button.
The bridge prints each marker it publishes. Stop it with Ctrl-C.

Update the laptop bridge and iPhone app together: this version uses a new BLE
characteristic and is not compatible with the earlier prototype. Messages may
contain up to 2048 UTF-8 bytes and are split across BLE notifications as needed.
Only one send can be in progress at a time; the buttons are disabled while a
message is being sent or the bridge is disconnected. Toggle buttons start off
each time a profile is opened and do not send an initial marker. Turning one
on sends `{"v":1,"class":"<button name>","uuid":"<32 hex>","flag":"start"}`;
turning it off sends an `end` marker with the same class and UUID, following
the PsychoPy `lsl-json-events` version 1 format. Each activation gets a new
UUID, and same-named buttons maintain independent blocks. Existing profiles
remain usable; their old toggle on/off messages are ignored.
Optionally enter a task name when editing a toggle. Its start marker includes
`"task":{"name":"<task name>"}`, which appears in the viewer's Task column.
Leave it blank to omit task metadata. Existing profiles need no migration.

### Run timeline and review tags

Beneath the controls, the rolling timeline shows a separate lane per button using
its selected color. Marker buttons draw vertical lines; events draw blocks, with
dashed outlines while open. Select the last **30s, 1 min, 2 min, 5 min, or 10 min**
below the plot. Closed events older than ten minutes are removed from the phone's
in-memory history; this does not remove anything from LSL recordings.
Short blocks have a minimum drawing width of 12 points (raw markers: 3 points),
including at the plot edges, so they remain visible at every time scale.
This minimum width does not change their actual duration.

The table below the plot lists retained events newest first, independently of the
selected plot window. It shows phone-side onset time, duration (or open status),
task, latest review tag, notes, and UUID. Scroll sideways to see all columns.
Raw marker rows are shown but cannot be tagged because they do not have block UUIDs.

Tap an open or completed event block, or its table row, to send a review tag: **Mark block for followup**,
**Mark as missed block**, **Mark as mistake**, or **Mark with notes** (requires text).
These send `{"v":1,"class":"<button name>","uuid":"<original UUID>","flag":"mod",
"resp":{"review_tag":"<selected label>","notes":"<text when using notes>"}}`.
The viewer merges this response metadata into the original event, without changing
its onset or offset. A later tag replaces `review_tag`; a later note replaces
`notes`. Fixed tags do not erase an earlier note. Sending requires a connected bridge.

The plot records when Bluetooth accepts each message on the phone, **not** the
laptop's LSL timestamps or proof of receipt. Timed ends are checked about every
100 ms while the run is visible; this is not a real-time timing guarantee.
If disconnected or busy at the deadline, the end remains pending and is retried
when the bridge is ready. The plot warns while an end is overdue, and the block
stays open until its end is sent, so the recorded duration will be longer.
Keep the app foregrounded and the phone unlocked. Background suspension delays
automatic ends; force quitting loses pending ends and the local history.

Toggle state changes only after all frames are accepted by Bluetooth and remains
visible during a disconnect. If you leave a run with open blocks, the app asks
whether to stay or end the run. Ending sends an end marker for each open block;
if a send fails, the screen stays open so you can reconnect and retry. Force
quitting or losing power can leave blocks open.

The BLE notification and LSL streams are not authenticated or encrypted by
this prototype. Use only in a trusted environment; do not send sensitive data.
The phone cannot confirm that a marker was received or recorded. End-of-run
closure only confirms Bluetooth accepted the messages, not that the laptop or
recorder received them. Apart from pending timed end markers, there is no
offline queue, and markers can be lost on disconnect. The phone reports that
Bluetooth accepted the marker, not that the bridge received it or an LSL
recorder saved it. Partial messages are discarded by the bridge.

## Timing limitations

Each LSL timestamp is taken on the **Mac when the first BLE notification callback
runs**, not when the iPhone button is pressed. It is in the Mac LSL clock
domain, so LSL can align it with other streams, but it includes unknown and
variable BLE and OS delivery delay. It does not compensate for that delay.
The 200–300 ms target is **not verified** and cannot be established from the
LSL timestamp alone. Measure button-to-Mac delay and jitter with an independent,
common-clock hardware reference before using the prototype for research.
Concurrent Wi-Fi and BLE can interfere, so repeat the measurement while the
fNIRS Wi-Fi connection is active.

## Tests

```sh
.venv/bin/python -m unittest discover -s bridge -v
```

The tests simulate BLE notifications and reconnection and exercise a local LSL
outlet/inlet. They do not replace a physical-device test.

Profile persistence and BLE framing can also be checked on macOS:

```sh
xcrun swiftc iPhone_LSL_Emulator/StudyProfile.swift iPhone_LSL_Emulator/ToggleBlocks.swift iPhone_LSL_Emulator/MarkerFrames.swift iPhone_LSL_Emulator/RunHistory.swift tests/ProfileTests.swift -o .venv/lsl-profile-tests
.venv/lsl-profile-tests
```
