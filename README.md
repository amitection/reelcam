<p align="center"><img src="art/icon.png" width="140" alt="ReelCam logo"></p>
<h1 align="center">ReelCam</h1>
<p align="center">Record Instagram reels on your Mac, with your iPhone or MacBook as the camera.<br>Free and open source. No account, no watermark, nothing leaves your Mac.</p>

<p align="center"><img src="art/tour.gif" width="720" alt="A tour of ReelCam: choosing a camera, the layout guides, changing the background, recording while the script follows your voice, and watching the take"></p>

## What it does

- **1080×1920 video**, saved straight to your Movies folder
- **4K from your iPhone** over a USB cable, for a sharper picture than Apple's wireless link
- **Teleprompter that follows your voice.** It moves as you speak, waits when you stop, and goes back if you say a line again. Keep a catalogue of scripts ready
- **Studio backgrounds** in eight plain shades, or your own room softly out of focus (Portrait) or hidden (Blur), as strong as you like. No green screen needed
- **Face centring** that follows you gently
- **Countdown** of 3, 5 or 10 seconds before it records, or none. The timer button is next to the record button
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

This builds ReelCam and puts it in the Applications folder inside your home folder. The first time you open it, allow the camera and microphone. The first time you turn on the teleprompter, allow speech recognition too.

## Shortcuts

| Keys | What they do |
|---|---|
| ⌘R | Start or stop recording (during the countdown: cancel) |
| ⌘P | Play the last recording |
| ⌘1 | Recordings |
| ⌘2 | Scripts |
| ⌘T | Teleprompter on or off |
| ⌘F | Flip left to right |
| ⌘L | Layout guides on or off |
| Space | Pause the teleprompter |
| ↑ ↓ | Move the script back or on (at a steady speed: faster or slower) |

## Record your first reel

1. Open ReelCam and pick your camera and microphone under **Source**.
2. Move back until your head fits the outline.
3. Under **Look**, pick a background, or blur your own room.
4. Under **Script**, write a script and switch the teleprompter on. Drag it next to the camera.
5. Press ⌘R, get ready while it counts down from 3, read, and press ⌘R again to stop.
6. Press ⌘P to watch it back. From there you can AirDrop it to your phone and post it.

## The sharpest picture: your iPhone by cable

ReelCam can take the iPhone's camera in 4K over a USB cable. The free app [Moblin](https://github.com/eerimoq/moblin) films on the phone and sends the picture to your Mac.

1. Install Moblin from the App Store and plug the iPhone into the Mac.
2. In ReelCam, pick **iPhone by cable (4K)** as the camera. Scan the code it shows with the iPhone's Camera app.
3. In Moblin, switch on **Portrait** and **Auto go live** under Settings > Streams > ReelCam. You only do steps 1 to 3 once.
4. Put the iPhone upright with Moblin open. If ReelCam is still waiting, tap **Go Live** in Moblin. Nothing goes online: the picture only travels through the cable.

The saved video is still 1080×1920, made from the 4K picture. The sound comes from the microphone you pick in ReelCam. Apple's own camera effects don't work this way, but ReelCam's backgrounds, Portrait and Blur do.

## Good to know

- The teleprompter listens on your Mac only. It needs a language your Mac can recognise offline: turn on Dictation for it in System Settings > Keyboard. For other languages it scrolls at a speed you set.
- Your scripts are plain text files in `Movies/ReelCam Scripts`.
- Without a cable: put the iPhone sideways, locked, with the back camera facing you. ReelCam makes the upright crop. Apple limits this link to about 1920×1440.
- With a studio background or blur, a chair back right behind your shoulders can show. Sit in front of a plain wall or use a low chair.

## Working on the code

`./build.sh test <video>` runs a video file through the picture and recording code. `./build.sh live <video>` drives the whole app with a video in place of the camera: recording, quitting, losing the camera, the teleprompter and backdrops. Neither needs a camera. To see what speech recognition hears in a video: `open ~/Applications/ReelCam.app --stdout heard.txt --args --hear <video>` (full paths).

## Licence and credit

ReelCam was created by Amit Prasad and is licensed under the [Apache License 2.0](LICENSE). You can use it, change it, share it and build on it, also commercially.

If you share ReelCam or something based on it, you must keep the copyright lines, say which files you changed, and include the [LICENSE](LICENSE) and the credit in [NOTICE](NOTICE). A visible "Based on ReelCam by Amit Prasad" with a link to this repository is very welcome.

The licence does not cover the ReelCam name and logo, so please give your own version its own.
