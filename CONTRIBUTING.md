# Helping out

You don't need to write code to help.

**Tried a camera or light that isn't on the tested list?** Open an issue with the model, your macOS version, what worked and what didn't. This is the most useful thing you can send.

**Found a bug?** Say what you did, what you expected and what happened. Copy any orange message from the app. Please don't post pictures of clients or private rooms.

**Want to change the code?**
1. Run `bash build.sh`.
2. Run the checks that need no camera: `"FX3 Director.app/Contents/MacOS/FX3Director" --selftest`
3. Try it with the demo camera: `"FX3 Director.app/Contents/MacOS/FX3Director" --demo`
4. Send a pull request that does one thing, and say how you tested it.

Other checks in `Tests.swift` use a real camera, light or OBS, and some record. Read one before you run it.

**House rules:** plain words on screen, never jargon. Never change a person's original recording. Never go live or record without a clear press from the user.
