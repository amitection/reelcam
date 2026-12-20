<p align="center"><img src="art/icon.png" width="140" alt="ReelCam logo"></p>
<h1 align="center">ReelCam</h1>
<p align="center">Record Instagram reels on your Mac, with your iPhone or MacBook as the camera.<br>Free and open source. No account, no watermark, nothing leaves your Mac.</p>

## What it does

- **1080×1920 video**, saved straight to your Movies folder
- **Teleprompter** that starts with the recording, with a catalogue of scripts you write in advance
- **Studio backdrops** in eight plain shades, or your own room blurred. No green screen needed
- **Face centring** that follows you gently
- **Layout guides** for your head, your captions and the parts Instagram covers
- **Framing and colour:** zoom, position, flip, brightness, contrast, saturation, warmth, sharpness
- **Recordings window** to play, share or delete your takes

## You need

- A Mac with Apple silicon and macOS 15 or later
- Apple's command line tools: `xcode-select --install`
- To use an iPhone: iPhone XR or later with iOS 16 or later, signed in to the same Apple Account as the Mac, with Wi-Fi and Bluetooth on

## Install

Open Terminal and run:

```
git clone https://github.com/amitection/reelcam.git
cd reelcam
./build.sh
```

This builds ReelCam and puts it in the Applications folder inside your home folder. The first time you open it, allow the camera and microphone.

## Shortcuts

| Keys | What they do |
|---|---|
| ⌘R | Start or stop recording |
| ⌘P | Play the last recording |
| ⌘1 | Recordings |
| ⌘2 | Scripts |
| ⌘T | Teleprompter on or off |
| ⌘F | Flip left to right |
| ⌘L | Layout guides on or off |
| Space, ↑ ↓ | While the teleprompter runs: pause, faster, slower |

## Record your first reel

1. Open ReelCam and pick your camera and microphone under **Source**.
2. Move back until your head fits the outline.
3. Under **Look**, pick a backdrop if you want one.
4. Under **Script**, write a script and switch the teleprompter on. Drag it next to the camera.
5. Press ⌘R, read, and press ⌘R again to stop.
6. Press ⌘P to watch it back. From there you can AirDrop it to your phone and post it.

## Good to know

- Your scripts are plain text files in `Movies/ReelCam Scripts`.
- Put the iPhone sideways, locked, with the back camera facing you. ReelCam makes the upright crop.
- Apple limits the iPhone-as-camera link to about 1920×1440. For the sharpest picture, film in 4K in the phone's own Camera app.
- With a backdrop, a chair back right behind your shoulders can show. Sit in front of a plain wall or use a low chair.

## Working on the code

`./build.sh test <video>` runs a video file through the picture and recording code. `./build.sh live <video>` drives the whole app with a video in place of the camera: recording, quitting, losing the camera, the teleprompter and backdrops. Neither needs a camera.

## Licence and credit

ReelCam was created by Amit Prasad and is licensed under the [Apache License 2.0](LICENSE). You can use it, change it, share it and build on it, also commercially.

If you share ReelCam or something based on it, you must keep the copyright lines, say which files you changed, and include the [LICENSE](LICENSE) and the credit in [NOTICE](NOTICE). A visible "Based on ReelCam by Amit Prasad" with a link to this repository is very welcome.

The licence does not cover the ReelCam name and logo, so please give your own version its own.
