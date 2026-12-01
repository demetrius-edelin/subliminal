# Subliminal

Subliminal is a menu bar app for macOS. It shows short text messages and images on the screen for a very short time. Each message comes on at a random position. Then it goes off again.

## Requirements

- macOS 14 (Sonoma) or later.
- A Mac with Apple silicon.
- Xcode or the Xcode Command Line Tools, to build the app.

## Build and start the app

1. Open a terminal in this folder.
2. Run the build script:

   ```bash
   ./build.sh
   ```

3. Start the app:

   ```bash
   open build/Subliminal.app
   ```

4. To keep the app, copy `build/Subliminal.app` to the `/Applications` folder.

The app does not show an icon in the Dock. It shows an eye icon in the menu bar. At the first start, the app opens the settings window.

The app does not need special permissions. It does not need Accessibility access or Screen Recording access.

## Use the app

1. Click the eye icon in the menu bar.
2. Click **Settings…**.
3. Add your messages:
   - Click **Add Text** to add a text message.
   - Click **Add Images…** to add one or more images. You can also drag image files onto the **Messages** section.
   - Click **Import Text File…** to add one text message for each line of a text file. You can also drag text files onto the **Messages** section.
4. Set the time on screen, the time between messages, and the style.
5. Click **Start**.

To stop the messages, click the eye icon, and then click **Stop**.

### Replace an image

1. Find the image in the **Messages** section.
2. Click **Replace…** in the row of the image.
3. Select the new image.

The message keeps its position in the list and its on/off setting.

### Text file format

The app makes one text message from each line of the file. The app ignores empty lines and lines that start with `#`. The app removes the spaces at the start and at the end of each line.

If a message is already in the list, the app does not add it again. The app reads files in UTF-8, UTF-16, and Windows-1252.

Example:

```text
# Morning messages
I am calm
I am focused
```

### Menu bar commands

| Command | Result |
|---|---|
| Start / Stop | Starts or stops the messages. |
| Test Flash | Shows one message with the current duration. |
| Slow Preview (1 Second) | Shows one message for one second. Use this command to examine the look of a message. |
| Settings… | Opens the settings window. |
| Quit Subliminal | Stops the app. |

## Settings

| Setting | Description |
|---|---|
| Show each message for | The time on screen, in display frames. The window also shows the time in milliseconds (ms). |
| Time between messages | The app selects a random time between the two values, in seconds. |
| Order | **Random** selects a random message each time. **Shuffle** shows each message one time before any message comes again. **In sequence** shows the messages in the list order. |
| Position | **Random position** or **Center**. The app keeps each message out of the camera notch area. |
| Screens | **All screens**, **Primary screen**, **Screen with the active window**, or **One random screen**. |
| Font, Size, Bold, Color | The style of text messages. |
| Random color for each message | Each text message gets a different bright color. |
| Dark outline | Adds a black outline to the text. The outline makes the text easier to see on light backgrounds. |
| Image size (longest side) | The length of the longest side of each image, in points. |
| Opacity | Low opacity makes the message less visible. |
| Random size for each message | Changes the size of each message to a random value from 50% to 150%. |

### Screen with the active window

With this setting, the app finds the front window of the active app. Then it shows the message on the screen with the largest part of that window.

The app reads the window list of the system. This list does not need a special permission.

If the active app has no window, the app uses the screen with the mouse pointer.

## Automatic pause

The app can stop the messages automatically. Before each message, the app examines these conditions:

| Setting | Condition |
|---|---|
| Pause while an app uses the camera | An app uses a camera. |
| Pause while an app uses the microphone | An app uses a microphone. |
| Pause while a full-screen app is in front | The front window of the active app covers a full screen. |

During a pause, the app skips the messages. The menu bar menu and the settings window show the reason. When the condition stops, the messages start again.

macOS does not tell apps about screen sharing. Thus the app cannot find screen sharing directly. During most video calls, an app uses the camera or the microphone. Thus the camera and microphone checks stop the messages during video calls.

The app also asks macOS to keep the messages out of screenshots and screen recordings. Some capture methods do not obey this request. Do not use this request as your only protection.

Some headsets have an input and an output in one device. While such a headset plays sound, it can show as in use. If the app stays paused for this reason, turn off the microphone check.

**Test Flash** and **Slow Preview** do not use the automatic pause.

## Start at login

1. Copy `build/Subliminal.app` to the `/Applications` folder.
2. Open the app from the `/Applications` folder.
3. In the settings window, turn on **Start at login**.
4. If macOS asks for approval, allow Subliminal in **System Settings > General > Login Items**.

To start the messages each time the app opens, turn on **Start messages automatically**.

## Timing

A display shows a new image at a fixed rate. This rate is the refresh rate. The app cannot show a message for less than one frame.

| Display | Refresh rate | 1 frame |
|---|---|---|
| MacBook Pro 14-inch or 16-inch (ProMotion) | 120 Hz | 8.3 ms. |
| Most external monitors | 60 Hz | 16.7 ms. |

For this reason, the duration setting uses frames, not milliseconds.

Each screen counts frames at its own refresh rate. Thus with **All screens**, the same message can stay on an external 60 Hz monitor two times longer than on a 120 Hz built-in display.

The app draws the messages with Metal. Metal is the graphics system of macOS. During a flash, the app sends one frame for each display refresh. Each frame has an exact display time on the clock of the display. Thus other work on the computer has no effect on the time on screen.

For each frame, the system tells the app the time that the frame came on the screen. The status line in the settings window shows this data:

- The measured time on screen of the last message.
- The number of dropped messages since the last start. A dropped message did not come on the screen. If there are no dropped messages, the status line does not show this number.

Tests on a MacBook Pro with a 120 Hz display and a 60 Hz monitor gave these results:

| Duration | Result |
|---|---|
| 1 frame | About 1 dropped message in 80 on the 60 Hz monitor. No dropped messages on the 120 Hz display. |
| 2 frames or more | No dropped messages. |

On the 120 Hz display, a message sometimes stays on the screen for one more frame.

## Where the app keeps its data

The app keeps its data in `~/Library/Application Support/Subliminal`:

- `settings.json` contains all the settings and the list of messages.
- The `Images` folder contains a copy of each image that you add. Thus you can move or delete the original files.

To reset the app, quit the app and delete this folder.

## Project structure

| File | Purpose |
|---|---|
| `Sources/Subliminal/SubliminalApp.swift` | Starts the app. |
| `Sources/Subliminal/AppDelegate.swift` | Sets up the menu bar item and the settings window. |
| `Sources/Subliminal/AppModel.swift` | Keeps the shared state of the app. |
| `Sources/Subliminal/Settings.swift` | Defines the settings and reads and writes the files. |
| `Sources/Subliminal/FlashController.swift` | Selects the messages and sets the time of each message. |
| `Sources/Subliminal/OverlayWindow.swift` | Shows a message on one screen with Metal for an exact number of frames. |
| `Sources/Subliminal/Renderer.swift` | Draws a text or an image into a bitmap. |
| `Sources/Subliminal/SystemActivity.swift` | Finds the active window and examines the camera and the microphone. |
| `Sources/Subliminal/ShuffleQueue.swift` | Gives the messages in a random order without repeats. |
| `Sources/Subliminal/SettingsView.swift` | Defines the settings window. |
| `build.sh` | Builds `build/Subliminal.app`. |
