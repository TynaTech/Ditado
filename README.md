# Ditado

[Português](README.pt-BR.md)

Voice dictation for the Mac: tap the right ⌘ twice, speak, and the text is pasted into the app you are using. Everything runs on your Mac: your voice never leaves it.

**[Download Ditado](https://github.com/TynaTech/Ditado/releases/latest/download/Ditado.dmg)** (free, for macOS 15.7 or newer on Apple silicon)

To check your Mac, open the Apple menu › About This Mac. The chip must be an Apple one (M1 or later). The app speaks English and Portuguese.

## Install

1. [Download Ditado.dmg](https://github.com/TynaTech/Ditado/releases/latest/download/Ditado.dmg) and open it. It is usually in your Downloads folder.
2. A window shows Ditado and the Applications folder. Drag Ditado onto Applications.
3. Open the Applications folder and open Ditado. macOS says the app was downloaded from the internet: click **Open**.
4. Ditado has no Dock icon. It lives in the menu bar, at the top of the screen, as a microphone. The first time, the window **Set Up Ditado** also opens.
5. **Voice Model.** It downloads by itself, only once. It is 574 MB, and your Mac needs about 900 MB of free space. You can watch the progress. If the connection drops or you quit, it continues from where it stopped. Wait for the green check.
6. **Microphone.** Click **Allow**, then **Allow** again in the macOS message.
7. **Input Monitoring.** Click **Allow**. In System Settings › Privacy & Security › Input Monitoring, turn on Ditado. If macOS offers to quit and reopen Ditado, accept.
8. **Accessibility.** Click **Allow**. In System Settings › Privacy & Security › Accessibility, turn on Ditado.
9. The window says **All set. Tap the right ⌘ twice and speak.** Close it and try.

Good to know:

- If you close the window before the end, choose **Set Up Ditado…** in the menu bar icon. While a permission is missing, the icon shows a small ✕.
- Ditado sets itself to open when you turn on the Mac. To change that, use **Options › Open at Login** in its menu.
- New versions arrive by themselves. Ditado looks once a day, downloads the new one and installs it after 5 minutes without use.

## Use

Click where you want the text, then:

| To | Do this |
|---|---|
| **Start** | Tap the right ⌘ twice, quickly. On an Apple keyboard, fn twice also works. Or choose **Start Dictation** in the menu. |
| **Finish** | Tap the same key once, or click ✓. |
| **Cancel** | Click ✕, or press Esc. Nothing is pasted. |

A small black bar appears at the bottom of the screen while you speak, with the words above it. Grey words may still change.

If you stop speaking for 10 seconds, the dictation ends by itself and the text is pasted. If you said nothing at all, it just closes.

The text also stays on the clipboard, so you can paste it again with ⌘V. It replaces what you had copied before.

For fn to work, choose **Do Nothing** in System Settings › Keyboard › Press 🌐 key to.

### The menu

- **History:** your last 10 texts. Click one to copy it.
- **Microphone:** choose which one records, or **macOS Default**.
- **Edit Dictionary…:** teach Ditado names and words (see below).
- **Recover Last Audio:** appears when a dictation did not become text, for example after a failure. It reads the saved audio again and copies the text.
- **Check for Updates…:** looks for a new version now.

Under **Options**:

| Option | What it does | At first |
|---|---|---|
| **Live Text** | Shows the words while you speak. | On |
| **Beep at Start** | Plays a beep when recording begins. | On |
| **Mute the Mac While Recording** | Silences the Mac's sound, except during a call. | On |
| **Press Return After Pasting** | Presses Return after the text, which sends the message in many apps. Not when the dictation ended by silence. | Off |
| **Open at Login** | Opens Ditado when you turn on the Mac. | On |
| **Spoken Language** | **Portuguese**, **English** or **Detect**. | Your Mac's language if it has only one and it is one of these; otherwise Detect |
| **App Language** | The language of the menus and windows. | **Automatic (Same as macOS)** |

### The dictionary

Choose **Edit Dictionary…** and write one name or term per line, the most important ones first. Save the file. The next dictation uses it.

To swap something that still comes out wrong, write a line like `wrong = right`:

```
Kubernetes
Grafana
cloud code = Claude Code
```

A swap changes whole words only. Capitals and accents do not matter. There is a limit to the number of terms; the menu tells you if some are being ignored.

## Permissions

| Permission | What it is for |
|---|---|
| **Microphone** | To record your voice. |
| **Input Monitoring** | To notice the right ⌘ (or fn) while you are in another app. |
| **Accessibility** | To paste the text into the open app, press Return if you chose that, find the screen you are working on, and catch Esc to cancel. |

## Privacy

Your voice is turned into text on your Mac, by the Whisper model that runs there. Ditado sends neither your voice nor your text anywhere. It has no account and collects no usage statistics.

What stays on your Mac, in `~/Library/Application Support/Ditado/`:

- **History:** the texts of the last 7 days. Older ones are removed the next time you open Ditado or dictate.
- **Recordings:** the audio is saved while you speak, so that nothing is lost if something fails. It is deleted as soon as the text is saved in the history, or when you cancel. If a dictation did not become text, the audio is kept for 7 days and removed the next time Ditado opens after that.
- **Dictionary** and **voice model**.

To see this folder, open Finder, choose **Go › Go to Folder…** and paste the path above.

Ditado also writes technical notes to the macOS log, such as how long a reading took and which app was in front. What you said is not in them.

The text you dictate is left on the clipboard. Like anything you copy, macOS or other apps can read it there.

Ditado uses the network for two things only:

1. Downloading the voice model, once, from Hugging Face.
2. Looking for a new version once a day, or when you ask, and downloading it from GitHub.

## Building from source

You need a Mac with Apple silicon, macOS 15.7 or newer, Xcode (tested with Xcode 27) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). No Apple developer account is needed.

```sh
git clone https://github.com/TynaTech/Ditado.git
cd Ditado
./scripts/fetch-deps.sh
xcodebuild -project Ditado.xcodeproj -scheme Ditado -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath .build -packageAuthorizationProvider netrc CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO build
```

The app is at `.build/Build/Products/Release/Ditado.app`.

- `fetch-deps.sh` downloads whisper.cpp and the voice detector, checks them and creates `Ditado.xcodeproj` from `project.yml`. Run it again when you add or remove files.
- A copy built this way is signed only for your Mac and does not update itself.
- macOS may ask for the permissions again after each new build. If Ditado is already turned on in the list but still reports it as missing, remove it from the list and add it again.

To run the tests:

```sh
xcodebuild -project Ditado.xcodeproj -scheme Ditado -destination 'platform=macOS,arch=arm64' -derivedDataPath .build -packageAuthorizationProvider netrc CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO test
```

The tests use the macOS voices Luciana (Portuguese) and Samantha (English). The tests that transcribe run only when the model is at `~/.cache/whisper-cpp/ggml-large-v3-turbo-q5_0.bin`.

## Contributing

Pull requests are welcome: read [CONTRIBUTING.md](CONTRIBUTING.md). There is no support channel, and Issues are turned off.

## License, name and icon

Ditado is free software under the [GNU General Public License, version 3](LICENSE). © 2026 Tyna Tech LLC.

The name "Ditado" and the icon are not covered by the license. If you distribute a changed version, give it another name and another icon.

Ditado is built on whisper.cpp, the Whisper model, Silero VAD and Sparkle. Their licenses are in **About Ditado**.
