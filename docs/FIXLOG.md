# Fix log

## 2026-11-05 Recording froze the app
Symptom: after Start Recording, the window stopped responding and Stop did nothing; the app sat at 100% CPU and grew to 6 GB while still writing audio.
Cause: the menu bar label showed `Text(start, style: .timer)`. Every tick changed the status item's width, so AppKit re-laid out the menu bar on the main thread continuously.
Fix: the menu bar item shows a static icon (red record icon while recording); the elapsed time lives in the recording bar inside the window and in the menu as "Recording since…". Interrupted recordings are now finished and transcribed on the next launch.
Rule: never put a live timer or other per-second content in a MenuBarExtra label.

## 2026-11-10 The call showed up on my side, with headphones on
Symptom: on an hour-long call with headphones, the mic side came back with stray, garbled scraps of what the others said, and some of my short replies missing.
Cause: three things. Headphones still leak a little (here about 34 dB under the call, 20 to 25 dB under my voice), and the speech model writes down speech at any level, garbling it. The levels the cleanup trusted were measured on the whole signal, where rumble under 100 Hz was louder than the leak. And the level frames drifted early (1.5 s over the hour), because a short read from the audio file dropped the rest of a frame.
Fix: the leak is silenced in the audio before the speech model hears my side (`EchoCleanup.bleedFrames`, `AfterCall.split`); levels are measured on the speech band (`HighPass`); `SpeechLevels` carries part-frames over between reads. On that call the mic side went from 12% off to 7% against a reference transcript.
Rule: clean the audio before the speech model, not its words after. Measure levels on the speech band. Never assume a file read fills the buffer.


## 2026-11-18 Call notes named the wrong people
Symptom: the call side of a transcript was labeled with the invite list ("Sam Rivera and Priya Natarajan", or "Priya, Jordan, and 17 others"), including the user themselves, and the model gave most to-dos to that label. A one-on-one went to an invitee who never joined.
Cause: the user's own address was never found. No account was named by an address, and the address guess counted every calendar on the Mac; other people's shared calendars, holidays, and subscriptions can keep the user's address under the four in five meetings it needs (likely, not observed: reading the calendar from a check would ask for access). With no own address, the user stayed on the call side; and naming that side from the invite list guessed who spoke.
Fix: the guess counts only the user's own calendars, also takes the main calendar's title when it's an address, and falls back to the address on nearly every meeting in the library (`Identity.ownAddress`). Settings > General shows and edits the name and addresses. The call side is named only when exactly one other person was invited; otherwise it's Them, and the model is told who Me is and that Them may be several people. `APP_RELABEL` brings past meetings up to the new names.
Rule: never name a speaker from an invite list unless there's only one other person on it. Count only the user's own calendars when guessing who they are.
