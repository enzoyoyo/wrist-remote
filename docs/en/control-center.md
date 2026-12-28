# Watch control center

[中文](../zh-CN/control-center.md)

Follow the [pairing guide](phone-watch-connection.md). Open the Watch control center. Tap the target at the upper left. Touchpad and presentation have a mode button at the bottom. In the other modes use the grid at the upper right. Mac control requires Accessibility permission. Actions expire and are not replayed after an interrupted connection.

## Controls

Drag to move the pointer, tap for a click, use the secondary button for a right click, and turn the crown to scroll. Media controls provide playback, track and volume actions. Presentation mode sends page and presentation controls to the foreground Mac app. Custom remote mappings remain available in More.

The iPhone button settings let you assign taps, double taps and long presses independently. The first two options let you choose a custom shortcut or open a Mac app. With both clients updated, sliding your finger more than 20 points from the starting position before a command fires cancels the gesture. Sliding away cannot undo an action that already fired.

## Audio

Watch audio requires the iPhone relay even when direct Mac control is available. Foreground dictation, local recording, and virtual microphone output are separate modes. Recording writes mono 16 kHz, 16 kbps AAC to M4A on the Mac. Wait for the Mac outcome before treating a recording as saved. The target locks and an elapsed timer appears during capture. Recording and wireless microphone mode stop at 115 seconds, on connection loss or on excessive backlog. The Mac lists the five latest recordings for playback and Finder reveal. Interrupted recordings do not resume on their own.

For microphone output, select an available virtual output device in the Mac app and select the same device as the input in the target app. The system default input and output are not changed. BlackHole 2ch is intentionally refused to protect an existing audio route. Actual audio, latency, and background behavior require real-device validation.

Open Codex 会话 and choose a conversation before holding the record button. Codex voice uses online transcription through the signed-in account. Dedicated native live dictation remains disabled. Use local recording to keep a file on the Mac.

## Television and reading

For an Android / Google TV, configure the actual local address and a local adb executable in the Mac app. Approve any required authorization on the television. The Watch has nine keys for directions, select, back, home, mute and play/pause. Use the crown for volume. The Mac provides 13 fixed actions. Apple TV is not supported by this adapter.

For reading, open 智表 on the iPhone or iPad, pair it with the same Mac, import or paste UTF-8 text, and start a reading session. Select that session on Watch to change paragraphs, pause, and adjust speed. The Watch shows your position and speed. Play at the end to restart. Scroll single-paragraph scripts on the reading device. Landscape mode keeps the controls accessible and mirroring reverses only the text. Remote control is limited to 智表 reading sessions.

Simulator results do not establish physical-device audio, haptics, background operation, or external-device behavior.
