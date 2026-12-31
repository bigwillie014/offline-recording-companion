# Offline Recording Companion

A SwiftUI iPhone app that saves a recording with its transcript and answer, then plays the local WAV after the source goes offline. The demo follows one fictional greenhouse inspection. The clip is synthesized speech and the answer is fixture text.

<img src="docs/offline-playback.png" width="320" alt="The iPhone simulator shows Source offline, the saved transcript and answer, and Playback complete.">

Both UI tests passed from a clean checkout with zero skips. The runner confirmed the source port was closed and the archived WAV was byte-identical before and after playback. [Simulator verification run](https://github.com/bigwillie014/offline-recording-companion/actions/runs/52885323688)

## Run the verified walkthrough

On a Mac with Xcode 16 or later, Python 3, and an installed iOS 17 or later iPhone simulator runtime, run this command from the repository root.

```sh
python3 tools/check_demo.py
```

The script creates a fresh iPhone simulator, builds the app, and starts the included sample server on an available loopback port. The simulator needs an active media output to finish audio playback. The manual **Offline playback** GitHub Actions workflow also runs this walkthrough on a disposable Mac.

1. The UI test taps **Save recording**. The runner compares the archived WAV byte for byte with the source and verifies the saved text.
2. The app terminates. The runner stops the source process and verifies that its port refuses connections.
3. A second UI test relaunches the app on the same simulator. It checks **Source offline**, the transcript, and the answer. It taps **Play recording** and waits for the audio player's end-of-item notification.
4. The runner rechecks the archived files, requires zero skipped tests, and removes the simulator it created.

To keep the XCTest results and the offline playback screenshot, supply a new output directory, for example `python3 tools/check_demo.py --results ~/Desktop/RecordingResults`.

## Try it by hand

Run `python3 Fixture/serve.py`, open `RecordingCompanion.xcodeproj` in Xcode, and run the **RecordingCompanion** scheme on an iPhone simulator. Tap **Save recording**. Stop the fixture with Ctrl+C, quit the app, and relaunch it. The archive shows the saved waveform, transcript, and answer. Tap **Play recording** to hear the question.

## How the archive works

The app validates the length and PCM format of the downloaded WAV and computes its waveform from the audio samples. It writes audio and metadata into a staging directory under Application Support, then moves the completed entry into the archive. Both files use iOS complete file protection, and the archive is excluded from backup. Relaunch reads the local archive independently of the source connection.

The sample WAV lives only in the loopback server's fixture directory. Playback opens the copy in the app's data container with `AVPlayer`. Simulator verification observes the player's end-of-item notification and file integrity. Speaker listening is a separate physical-device check.

[Archive implementation](Companion/Recording.swift) · [Source and playback](Companion/Library.swift) · [Simulator tests](UITests/ArchiveWalkthrough.swift)
