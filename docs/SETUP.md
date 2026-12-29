# Setup guide

Do these in order. Stop as soon as you have what you need: each part works without the ones after it.

## 1. Build and open
Run `bash build.sh`, then open **FX3 Director.app**. macOS will ask for the camera, microphone and speech recognition. Allow the ones you want to use.

Press **Try the demo camera** to look around first.

## 2. Claude (the director's brain)
1. Install [Claude Code](https://claude.com/claude-code).
2. Open Terminal, run `claude` once and sign in.

The app finds it by itself. You can switch between a sharper and a faster model at the top right.

## 3. Camera
1. On the FX3, turn on **Remote Shooting (PC Remote)** and choose **USB**.
2. Plug a USB-C **data** cable into the camera and the Mac. A charge-only cable won't work.
3. If the camera asks, choose Remote Shooting.
4. Quit Imaging Edge and Photos. They can hold on to the camera.

You should see a green tick and your live picture.

## 4. Light
1. Install and open **amaran Desktop**, and add your light there.
2. Leave it open. Your light appears in FX3 Director within a few seconds.

## 5. OBS (to record on the Mac)
1. Install [OBS](https://obsproject.com) and open it once, then quit it.
2. Plug your HDMI capture card into the camera and the Mac.
3. In FX3 Director press **Connect OBS**. It turns on OBS's remote control and makes its own setup called "FX3 Director". Your other OBS setups are left alone.

Recordings go to **Movies > FX3 Director**. For Google Meet and similar, choose **OBS Virtual Camera** as your camera.

On calls, wear headphones. Otherwise the other person is recorded twice.

## 6. Tell it about your room
This is the step that makes the advice good. Copy the example file:

```bash
mkdir -p ~/Library/Application\ Support/FX3\ Director && cp rig.example.json ~/Library/Application\ Support/FX3\ Director/rig.json
```

Open it and change it to match your desk:

| Setting | What to write |
|---|---|
| `captureCard` | Part of your capture card's name. Leave empty to use the first one found |
| `microphone` | Part of your microphone's name. Leave empty for the Mac's own choice |
| `light` | Where your light is and what is on it, in plain words |

Quit and reopen the app.

## 7. First shoot
1. Pick **Day** or **Night**, then click a look.
2. Do what it asks. Say "done", "I can't", or ask it why.
3. When it says you're set, press **REC**.

Like how it looks? Open the three-dot menu on a set and choose **Save what I have now**.

## If something goes wrong
| You see | Try |
|---|---|
| "It isn't accepting control" | Set the camera's USB mode to Remote Shooting, then press Reconnect |
| The light isn't listed | Open amaran Desktop and check the light is on and added there |
| "OBS is open, but its remote control is off" | Quit OBS, then press Connect OBS |
| It can't hear you | Turn on Dictation in System Settings > Keyboard |
| "Claude didn't answer" | Run `claude` in Terminal and check you're signed in |
| The picture is squeezed in a call | Choose OBS Virtual Camera in the call app, not the capture card |
