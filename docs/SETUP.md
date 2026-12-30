# Setup guide

Do these in order. Stop as soon as you have what you need: each part works without the ones after it.

## 1. Build and open
Run `zsh build.sh`, then open **FX3 Director.app**. macOS will ask for the camera, microphone and speech recognition. Allow the ones you want to use.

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

### LEDLYD Integration

Open **Window → LEDLYD Integration**. For just the light, quit FX3 Director and double-click [LEDLYD Integration.command](../LEDLYD%20Integration.command). This opens the standalone window without starting camera, microphone, amaran, AI or OBS services. Quit and reopen the main app to return to the full director.

**Try demo** simulates a white key light and an HSI colour backlight in memory. For the same demo from Terminal, run `"./FX3 Director.app/Contents/MacOS/FX3Director" --ledlyd --demo`.

1. Choose white (CCT) or colour (HSI) on the lamp or in the phone app. Disconnect the phone app and any other controller before connecting from the Mac.
2. Click **Find lamps** and grant Bluetooth access if prompted. Select a lamp. The search recognises `LTF_MWRGB`, `LYD_MWRGB` and `Bough_Systems` names. Check the reading against the lamp before adjusting it.
3. Name the lamp and choose **Add light** to connect another. Select a lamp to see its own controls, confirmed reading and status. Each connection stays independent.
4. **Adjustments are live.** Sliders, step buttons, quick presets, colour swatches and **Use preset** set the selected lamp’s target immediately. During a fast drag the app groups nearby changes and sends the latest target.
5. While **Updating**, the lamp’s last confirmed reading appears separately from the target. Once the update finishes, check **Last reading** before using **Save reading**. You can recall only presets compatible with the selected lamp. Demo presets disappear when you end the demo.
6. Use **Disconnect** for one light or **Disconnect all** before switching the whole setup to another controller.

**White controls** appear when the lamp reports a valid stored colour temperature. Adjust brightness and temperature or pick a quick temperature preset. The controls allow 1–100% brightness and 2500–9900 K in 100 K steps. Your lamp may support a narrower range.

If the light moves down and stops at 2600 or 2700 K when you ask for a lower temperature, the slider may use that minimum for this connection. **At minimum** means live adjustments are still available. To save a minimum across connections, choose **Use 2700 K as minimum for this light** when offered. **Reset range** restores the full slider. Setting or resetting the minimum leaves the lamp unchanged. Presets below the minimum are hidden until the range allows them again.

**Colour controls** appear only after a valid HSI report during this connection. If you change the mode on the lamp, click the refresh arrow. Adjust brightness, hue and saturation or choose a colour swatch. An RGB name alone cannot confirm colour support.

Finding, connecting, refreshing and saving a reading leave the light unchanged. You can move the temperature slider while the lamp is updating brightness. The app waits for confirmation before sending the latest setting.

**From light** means the controls have picked up the lamp’s current values. You can keep adjusting immediately. If the lamp reports a different setting after several checks, the app drops pending edits. No manual refresh is needed.

**Reconnecting** means the app is trying to reach the same light again. It reads the light before enabling adjustments and never replays an interrupted command. If all three attempts fail, check the light’s power and range, then click **Reconnect**. Other lights remain independent.

This integration requires connected mode. Broadcast-only lamps, power and effects are unsupported. A matching name does not guarantee compatibility. Mac discovery has shown a matching device. Readings, adjustments, colour and simultaneous connections still need physical verification on Mac. The director and its automatic looks cannot change these lights.

### amaran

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
| The amaran light isn't listed | Open amaran Desktop and check the light is on and added there |
| "OBS is open, but its remote control is off" | Quit OBS, then press Connect OBS |
| It can't hear you | Turn on Dictation in System Settings > Keyboard |
| "Claude didn't answer" | Run `claude` in Terminal and check you're signed in |
| The picture is squeezed in a call | Choose OBS Virtual Camera in the call app, not the capture card |
