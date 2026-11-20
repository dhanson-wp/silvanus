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

## 2026-11-19 Glued and broken words in a real call
Symptom: a 52-minute call's transcript had words run together ("theespresso", "siteversus") and words split ("f ar", "gener al"), and short replies like "Yeah." and "Um" broke the other side's sentences into fragments.
Cause: the speech model sometimes sends a word's leading space as a token of its own; the word builder dropped the empty piece and lost the word start with it. Pieces of one word can also arrive 0.32 s apart, and any gap over 0.3 s started a new word.
Fix: a bare space token starts the next word, and only a gap over a second splits a word (`TranscriptBuilder.words`). A short line said over the other side's paragraph waits until it ends (`TranscriptLayout.paragraphs`). On that call: joined words 7 to 0, split words 6 to 0, transcript entries 348 to 130.
Rule: a token that's only a space still carries meaning. Check word building on real token timings, not made-up ones.

## 2026-11-19 Different people became one speaker, and saved voices were loose enough to name strangers
Symptom: on three recorded calls, the voice split put different people into one voice in two of them. On spoken test audio, two different voices measured 0.54 to 0.68 apart (cosine distance), inside the saved-voice threshold of 0.65, so a new voice that close to a saved one would have been named as that person.
Cause: FluidAudio's default clustering threshold, 0.6, joins voices up to cosine distance 0.4, and people on a real call can be closer than that. The saved-voice threshold was a guess, looser than the split itself.
Fix: the split clusters at 0.8 (`VoiceSplitter.defaultThreshold`, distance 0.2), which kept the people apart on all three calls. A saved voice names a new one at distance 0.3 or less, and 0.1 clear of the next saved person (`VoiceSimilarity.threshold`, `margin`); up to 0.4 it's only a suggestion. On spoken test voices (the audio self-test's `say` voices Samantha and Daniel, about 90 s per meeting, two meetings) the same voice measured 0.018 apart across meetings and different voices 0.628 or more (0.543 on a shorter first fixture). On recorded calls, one person measured about 0.16 apart across two calls and different people 0.55 or more. A first pick of 0.2 sat too close above that 0.16. A voice counts as a person when it talks at least 5 s, and either 30 s or 5% of the call side (`SpeakerNaming.isSubstantial`). Splitting takes under a second per minute of call (30 s for 52 minutes, 46 s for 85, 78 s for a 2-hour test file) and peaked at 1.2 GB on the 2-hour file, so it runs in one piece.
Rule: the saved-voice threshold sits between how far one person drifts across meetings and how close two different people come: the same person under `threshold`, different people over `threshold + margin`. Retune it from measured distances on both test voices and recorded calls; `APP_SPEAKERS` prints each voice's distance to every saved person.
