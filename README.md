# Jarvis Voice for Skydive

A macOS menu bar app that reads Skydive replies aloud. Start with a built-in British voice, change the pace and electronic effect, or install a local neural voice. Speech synthesis runs on your Mac without a separate account or API key.

## Build and run

Use an Apple silicon Mac with macOS 26 or later and Apple's Command Line Tools. If you need the tools, run `xcode-select --install` first. From the root of this repository, run the following commands.

```sh
./Build.command
open "$HOME/Library/Developer/JarvisVoice/Build/JarvisVoice.app"
```

The build script compiles the Swift sources, signs the app locally and checks the final signature. It builds in your local Developer folder so iCloud Drive cannot add Finder metadata to the signed app when the project lives in Documents. Set `JARVIS_BUILD_DIR` to choose another local, unsynced output folder. Each build prints the app's location.

If you built an earlier version, quit it and use the new path above. The old `Build/JarvisVoice.app` inside the checkout stays untouched. If you move the app to Applications, do that before granting permissions.

Choose **Preview voice** to hear the current preset. Closing the window keeps the waveform icon in the menu bar. Use **Quit** to stop the app.

## Send a reply to the reader

Choose **Set up with Skydive → Copy instructions**. Paste the instructions into a Skydive session or add them to its existing custom instructions. Keep Jarvis Voice running.

When Skydive follows the instructions, it opens **Direct reply**, enters its answer and presses Return. The reader can speak without waiting for a visible note. This briefly changes keyboard focus and depends on Skydive performing the shortcut. The app has no direct connection to the model's response stream.

| Shortcut | Action |
| --- | --- |
| Control + Option + K | Open Direct reply. Return speaks the text and Escape cancels. |
| Control + Option + J | Read copied text once. |
| Control + Option + . | Stop speaking and clear the queue. |

The window and menu also offer pause, resume, stop and replay. If a shortcut conflicts with another app, use the corresponding button.

## Optional automatic reading

Select a source, then switch on **Auto-read Skydive**. It starts off each time the app launches. The reader filters microphone mute and unmute notices. Use **Read now** for a reply that was already visible when you started.

When a note grows by whole words, Auto-read speaks the new part. When a word or number changes, the reader repeats the corrected text so you hear the full value.

| Source | How it gets text | macOS permission |
| --- | --- | --- |
| Direct reply or clipboard | Text submitted to the field or explicitly copied for playback | Neither recording nor Accessibility |
| Text events | Skydive announcements and read-only text | Accessibility |
| On-screen notes | Local text recognition in Skydive windows | Screen & System Audio Recording |

Grant the permission for your chosen source under **System Settings → Privacy & Security**. Reopen the app if prompted, then enable Auto-read again. New builds can require fresh permission. To change sources, turn Auto-read off first.

If a drawn note is missing from **Text events**, try **On-screen notes**. The launcher is excluded by default. Enabling it in the info panel may read typed prompts aloud. For short-lived replies or technical text, copy the exact words and press Control + Option + J.

## Optional voice packs

Open **Voice packs**, choose **Install Paradee** or **Install Kokoro**, and leave the app open during setup. Choose a speaker under **Voice**. For a subtle effect, try 1.05–1.10× speed and 20–35% effect. Setting the effect to 0% switches off pitch changes and electronic processing.

| Pack | Model and voice data | British voices |
| --- | ---: | --- |
| [Paradee 8M v1.3](https://huggingface.co/sahilmahendrakar/Paradee-8M-v1.3) | ~8.5 MB | Fable, Isabella |
| [Kokoro 82M](https://huggingface.co/hexgrad/Kokoro-82M) · [ONNX files](https://github.com/thewh1teagle/kokoro-onnx/releases/tag/model-files-v1.1) | ~354 MB | George, Fable, Daniel, Lewis, Isabella |

The downloads exclude a shared Python runtime and dependencies. Allow about 2 GB of free space for setup. The installer uses the Command Line Tools Python and pip to install [uv](https://pypi.org/project/uv/0.11.6/), then creates an isolated Python 3.12 environment with [kokoro-onnx](https://pypi.org/project/kokoro-onnx/0.6.1/). It downloads the selected model separately. Paradee uses eSpeak NG for British English phonemes, so pronunciation can differ from its dictionary-based demos.

If setup fails, open **Voice packs → Show files and setup log** and check `setup.log`. If a neural voice fails during playback, the app tries a macOS voice. To remove both packs and their runtime, quit Jarvis Voice and move `~/Library/Application Support/JarvisVoice/Neural-v1` to the Trash.

## Privacy

Jarvis Voice needs no microphone access. Screen Recording and Accessibility grant broad macOS permissions. Auto-read targets Skydive windows or its accessibility tree. The app processes captures and reply text in memory and saves voice and source preferences locally. The clipboard command skips content marked private by its source.

The optional installer needs internet access to fetch software and model files. Skydive itself still uses its own connection, permissions, account and allowance. Use headphones during voice input to keep speech out of the microphone.

## Development

`Source/` contains the Swift app. `Resources/` contains the optional Python installer and speech worker. `Tests/` contains the reader checks. Run `./Tests/Run.command` for the standard checks. Add `--build` to verify a fresh build and a rebuild in a temporary home folder, or `--ocr` to read a synthetic note using Apple Vision. The checks do not download models.

Maintained by [@KleinDokja23](https://github.com/KleinDokja23).
