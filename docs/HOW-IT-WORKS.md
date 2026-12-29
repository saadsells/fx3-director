# How it works

About 3,900 lines of Swift, with no outside packages.

## One round of directing
1. Take the newest still from the camera.
2. Measure it: brightness, blown-out areas, crushed blacks, colour balance.
3. Send Claude the still, the numbers, the exact values the camera allows now, and what has been said so far.
4. Claude answers in a fixed form: what to say, one thing to ask for, and which settings to change.
5. The app applies the settings and reads each one back.
6. It speaks, then waits for you to answer or for the picture to change and settle.
7. Repeat, usually until it says you're ready.

Claude runs through the Claude Code login on the Mac with its tools switched off. It can look and answer, nothing else.

## The files
| File | Job |
|---|---|
| `App.swift` | The window |
| `Director.swift` | The director: what it knows, how it decides, takes and reviews |
| `Claude.swift` | Asks Claude a question about a picture |
| `Camera.swift`, `Sony.swift` | Talks to the FX3 over USB |
| `Amaran.swift` | Talks to the light |
| `OBS.swift` | Sets up OBS, records and streams |
| `Sets.swift` | The 26 looks |
| `Grade.swift`, `Correct.swift` | Colour looks, correction and matching |
| `Skin.swift` | Skin clean-up on finished videos |
| `Listener.swift`, `Voice.swift` | Hearing you and speaking to you |
| `Rig.swift` | Your desk: capture card, microphone, light |
| `Demo.swift` | The pretend camera |
| `Tests.swift`, `LightTests.swift` | Checks |

## Change how it directs
The director's taste is plain English at the top of `Director.swift`, under `static let system`. Edit it, run `bash build.sh`, and you have a different director. This is the best place to start.

## Add a look
Copy a line in `Sets.swift`, then change the name, the room, the camera and the light.

## A known limit
The FX3 sends a slightly different picture over HDMI than over USB. `Grade.usb` corrects for that. It was measured on one camera with one capture card, so your colours may be slightly off. `Tests.pairs` is how it was measured.
