# Glossary

Every word Silvanus puts on screen. One name per idea.

| Term | Means | Not |
| --- | --- | --- |
| Meeting | One recorded or imported conversation: notes, transcript, audio, and details | call, session, note, recording (as a noun for the whole thing) |
| Recording | The state of capturing audio for a meeting right now | session, capture |
| New Meeting | Start a meeting page for notes, without recording | New Note, New Session |
| Start Recording | Begin capturing audio: into the open meeting if it has no audio yet, otherwise a new one | Record, New Session |
| Quick Note | The microphone button: a new meeting that starts recording right away (⌥⌘N) | Voice memo, Quick record |
| Record This Meeting | Start Recording, when it will record into the open meeting | |
| Stop | End the recording; transcription starts | End, Finish |
| Pause / Resume | Stop writing audio for a while, then continue in the same meeting; nothing is kept while paused, and the time leaves the pause out (⇧⌘P, the recording controls, the menu bar) | Mute, Hold |
| My notes | What I type on a meeting's page | Memos, Notes (alone), Notepad |
| Transcript | Who said what, with times | captions, text |
| Draft | The live transcript shown during the recording; replaced after Stop | live captions, preview |
| Transcribing | The after-call pass that turns audio into the transcript | Processing, Analyzing |
| Summary | The view holding agent notes and, for imported meetings, the Granola summary | AI notes, Overview |
| Agent notes | Text agents write into a meeting through the MCP server | AI summary |
| Me | The microphone side of a meeting; shown as Your name once it's set | You, Mic, Host |
| Them | The call-audio side, before speakers are named, unless exactly one other person was invited (then it's their name). It may be several people | Others, Remote, System, "Priya, Jordan, and 3 others" |
| Speaker | One voice in the call audio, named or numbered | Participant, Voice (in labels) |
| Speaker 1, Speaker 2… | A call voice with no name yet, numbered in the order each first speaks; shown after its color dot in the transcript | Unknown, Guest, Voice 1 |
| Name speakers | The card at the top of a meeting's Transcript and Summary while a voice that talked enough has no name: "2 speakers need names" (or "1 speaker needs a name"), a row per voice (its dot, Play, talk time, the longest thing it said, a name field with the people on the call in its menu), then Not Now and Done. With Name speakers from Zoom and Meet off it adds "Turn on Name speakers from Zoom and Meet in Settings to skip this next time." Also the sidebar row's marker for such a meeting, which stays until every voice has a name | Identify speakers, Label voices |
| Done | The Name speakers card's button: names each voice that has a name typed, and puts the card away | Save, Apply, OK |
| Rename Speaker… | Meeting > Rename Speaker… (⌥⌘R), a click on a voice's label in the transcript, or its context menu: a new name for every turn of that voice ("Every turn of (name) in this meeting gets the new name."), which is also taught to Saved Voices | Edit speaker, Relabel |
| Find Speakers | Meeting > Find Speakers (⌥⌘S), and the sidebar row's menu: split a meeting's call audio into speakers again and name them, keeping names you gave. Off while the meeting records or transcribes or its to-dos and summary are being written, and for a meeting with no call audio. While it runs: "Finding speakers…" | Rediarize, Detect speakers, Rescan |
| Speakers couldn't be told apart | The line on a meeting's Transcript when the call audio couldn't be split, put together ("The call audio couldn't be put together: (reason)"), or found ("This meeting has no call audio."), with the reason in its tooltip and Retry (Find Speakers) | Diarization failed |
| Recognized from earlier meetings | A voice label's tooltip when its name came from a saved voice | Matched, Auto-named |
| Name Speakers | Assign names to the voices in a meeting | Identify, Label |
| Recording controls | The small floating bar shown for the whole recording, whichever app is in front: the grip, the state and time, five level bars, Pause/Resume, and Stop. Its VoiceOver name is "Silvanus recording controls" | Recording pill, toolbar, HUD, Recording bar |
| Show Recording Controls / Hide Recording Controls | The menu bar and Window menu items that bring the recording controls back or put them away for this recording; hiding isn't stopping | Close, Dismiss |
| Reset Recording Controls Position | The menu bar and Window menu item (and Home on the focused grip) that puts the recording controls back at the bottom center above the Dock | Reset Position, Recenter |
| Move recording controls | The grip's VoiceOver name: drag it, or focus it and use the arrow keys (Shift moves farther) | Drag handle |
| Paused | The recording controls' state while paused; the note above reads "Audio isn't being saved." and the time reads "12:34 paused" | On hold, Muted |
| Audio lost | The recording controls' state when the microphone stops capturing (a device that won't come back, a disk that can't be written); the time holds ("12:34 stopped"), nothing is saved, and the note reads "The microphone stopped. Check your audio devices, then retry." Silence is never Audio lost | Audio interrupted, Disconnected, Error |
| Retry | On the recording controls, the menu bar, and the banner while audio is lost: start the microphone again in the same meeting; also the banner's action after a failed transcription | Reconnect, Try again |
| Mic only | The recording controls' state when call audio stopped and the microphone records on its own; the menu bar offers Retry Call Audio | Mic-only mode |
| Retry Call Audio | The menu bar item that starts call audio again while the recording is Mic only | Reconnect system audio |
| Record Meeting | The menu bar item shown while a detected call waits to be recorded, after Not now too, until the call ends | Record This Call |
| Meeting detected | The floating prompt shown once per call when a call app starts using the microphone while Silvanus isn't recording: "Meeting detected", "Silvanus · (App) is using your microphone", "Start recording this meeting?", with Not now and Record meeting. When no one app is known to use the microphone it reads "Microphone in use", "Start a recording?", and Start recording. No countdown: it stays until answered or the call ends | Call detected, Incoming meeting, Notification |
| Not now | The Meeting detected prompt's dismiss button: hides it for this call only; nothing is recorded, and Record Meeting stays in the menu bar | Dismiss, Ignore |
| Recording since (time) | The menu bar item's line while recording ("Recording since 10:30 AM"); a clock time, never a running timer | Recording for, Live |
| Open Silvanus | The menu bar item that brings the window forward | Show App |
| Timestamp | The time a note line or transcript block starts, from the start of the meeting | time code |
| Microphone access / System audio access | The two macOS permissions Silvanus needs | Mic permission, Screen Recording |
| Silvanus needs two permissions to record | The sheet the first Start Recording opens when access is missing; its buttons are Allow Microphone Access, Allow System Audio Access, Open System Settings…, Not Now, and Start Recording (or Quick Note) | Grant access, Setup |
| Recording your microphone only. (reason) | The warning when call audio couldn't start; the microphone records on its own | Mic-only mode |
| Call ended | The note above the recording controls when a recording started during a call sees no call app using audio (the microphone, or playing the call, so muted still counts as in the call) for 15 seconds: "Call ended. Stopping in 10 seconds.", with Keep recording. Never from silence: talking alone in a call is normal | Call over, Meeting ended, Hung up |
| Stopping in 10 seconds | The countdown in the Call ended note, one second at a time down to "Stopping in 1 second"; at 0 the recording stops as Stop does | Auto-stop, Ending in |
| Keep recording | The Call ended note's button: records on, and the recording won't stop on its own until a new call starts using the microphone | Cancel, Don't stop, Continue |
| Nothing was recorded. | The banner after a Stop that came before any audio; nothing is transcribed | Empty recording |
| Couldn't restart the microphone: (reason) | Why audio is lost after the microphone changed and couldn't come back, or Retry couldn't start it | Device error |
| A meeting is recording. Stop and quit? | What ⌘Q asks while recording; Stop and Quit saves the recording (it's transcribed at the next launch), Cancel keeps recording | Are you sure? |
| Transcription failed. (reason) | The open meeting's banner while its transcription has failed, with Retry; after 3 failures in a row it isn't retried on its own | Error, Failed to process |
| Couldn't start recording: (reason) / Couldn't write audio: (reason) | Why a recording didn't start, or why audio is lost; the audio saved so far is kept | Recording error, Capture failed |
| Couldn't transcribe this meeting: (reason) | The banner when the after-call pass fails; Retry runs it again on the saved audio | Transcription error |
| Close | Dismisses a banner | Dismiss, OK |
| Finished transcribing an interrupted recording | The banner after a recording cut off by a quit or crash is transcribed at launch | Recovered, Restored |
| Transcribing… | The canvas header's label, with its bar, while the after-call pass runs | Processing… |
| Folder | A group of meetings the user makes | Project, Space, Tag |
| All meetings | The sidebar's list with no folder chosen: every meeting | All Notes, Everything, Inbox |
| Folders | The sidebar section that lists every folder, under the meetings | Collections, Groups |
| Today / Yesterday | Sidebar day headings; older days show the weekday, then the date ("Mon, Nov 2") | Recent, Earlier |
| No meetings yet | The sidebar when there are no meetings at all | Empty, Nothing here |
| No meetings in this folder | The sidebar when the chosen folder holds no meetings | Folder is empty |
| Move to Trash | Remove a meeting so it can be restored from the Trash | Delete (unless it can't come back) |
| Attendees | The people in a meeting, listed from the date chip; "No attendees" when there are none | Participants, Guests |
| Add to folder | The folder chip on a meeting that isn't in a folder; its menu (and Meeting > Move to Folder) has the folders, None, and New Folder… | Move to Project, Tag |
| To-dos | The heading over a meeting's to-do list on Summary: checkboxes the local model wrote from the transcript, which can be ticked, edited, and added to | Action items, Tasks, Next steps |
| To-dos (sidebar) | The sidebar row above the meetings, with the count of open to-dos, and the page it opens (also View > To-dos, ⇧⌘T): My to-dos first, then every meeting's open to-dos, grouped by meeting | Tasks, Inbox, Action items |
| My to-dos | The To-dos page's first list: to-dos that belong to no meeting | Personal, Inbox, General |
| New to-do | The field at the end of each list on the To-dos page (type, then Return); and Meeting > New To-do (⌥⌘T), which adds a to-do with these words to the open meeting, selected to type over | Add task, Add item |
| Delete To-do | A to-do's menu on the To-dos page, with Mark as Done or Mark as Not Done | Remove, Trash |
| Write To-dos | The button on Summary and the Meeting menu item (⌃⌘T): list the to-dos from the open meeting's transcript again, keeping what was ticked, edited, or added | Generate, Regenerate, Extract action items |
| Writing to-dos… | The Summary view while the first list is being written | Generating, Thinking |
| Writing… | A Write Summary or Write To-dos button on Summary while its file is being written; the button is off until it's done | Generating…, Working…, Loading |
| No to-dos from this call. | The to-do list's one line when the model found nothing to do | No action items, Nothing to do |
| Couldn't write to-dos: (reason) | Summary, beside the Write buttons, when the list couldn't be written | To-do error, Generation failed |
| Write Summary | The button on Summary and the Meeting menu item (⌃⌘U): the local model summarizes the open meeting's transcript into Overview, Decisions, and Open questions, above any summary that was already there | Generate summary, Summarize, AI notes |
| Writing the summary… | The Summary view while the first summary is being written | Generating, Summarizing |
| Couldn't write the summary: (reason) | Summary, beside the Write buttons, when the summary couldn't be written | Summary error |
| Home | The sidebar's first row and View > Home (⇧⌘H): closes the open meeting and shows Coming up | Dashboard, Today, Start |
| Coming up | Home's heading and card: this week's calendar events (today and the next six days), by day, each with its title, time, and attendee circles. Today always shows ("Nothing on your calendar" when it's empty); later days only when they have events. Home's card before the calendar is connected reads "See this week's calls and who's on them, and get recordings titled for you." | Upcoming, Agenda, Schedule |
| Show More | The button under Coming up when the week has more than about six events: shows every day, beside "(N) more events this week". Then it reads Show Less. View > Whole Week on Home (⌃⌘W) does the same from the menu | Expand, See all, Load more |
| Attendee circles | The overlapping circles on a Coming up event: each person's Contacts photo or their initials, up to four, or three and "+N". Hovering a circle shows the person's name; hovering "+N" names the rest. Clicking the circles opens the event, like the rest of the row | Avatars, Faces, Bubbles |
| Join | The button on a Coming up event with a Zoom, Meet, or Teams link: opens the call | Open link, Launch |
| Connect Calendar | The button on Home and in Settings > Calendar that asks macOS for calendar access, once, then for Contacts (for attendee photos) if it hasn't been asked; after it, Settings shows Connected. If access was turned down the button is Open System Settings… and the line reads "Calendar access is off for Silvanus." | Link calendar, Sign in, Sync |
| Photos from Contacts | The Settings > Calendar row for attendee photos: "Shows the people on your upcoming calls with their Contacts photos." Its button, Connect Contacts, asks macOS once; then it reads Connected. Turned down, the button is Open System Settings… and the line reads "Contacts access is off for Silvanus. People show as their initials." Photos are matched by email address only | Address Book, Sync contacts, Gravatar |
| Add Google Calendar… | The button in Settings > Calendar (and on Home when nothing's coming up) that opens System Settings > Internet Accounts, where a Google account is added with Calendars on; the row above it reads "Reading calendars from: (accounts)." or "No calendar accounts on this Mac yet." | Sign in with Google, Link Google |
| Check for Updates… | Silvanus menu item under About: asks the update feed for a newer version now. Settings > General has "Check for updates automatically" (once a day; Silvanus asks before installing). Both are off in builds made from source | Software Update, Upgrade |
| Settings (sidebar) | The sidebar's last row: opens Settings, like ⌘, | Preferences, Gear |
| No summary yet | The Summary view before a meeting has one | Nothing here |
| No transcript yet | The Transcript view before a meeting has one | No captions |
| Settings | The panes that open inside the main window (⌘,): General, Appearance, Calendar, About, Transcription, Speakers, Summaries | Preferences, Options |
| Your name | The first General row: a field for the name the transcript shows for your side and the model that writes to-dos is told; empty shows Me, and the field's placeholder is this Mac's account name. Description: "Names your side of transcripts and to-dos. Empty shows Me." | Display name, Username, Me name |
| Your email addresses | The second General row: your own addresses, separated by commas, so you're never named as the call side. Filled in from your calendar and meetings until you type your own; clearing it goes back to those. Description: "Keeps you off the other side of a call. Separate with commas." | Accounts, Emails, Identities |
| Show in Dock | The General switch that keeps Silvanus's icon in the Dock | Dock icon |
| Prompt when a meeting starts | The General switch (on by default) that shows Meeting detected when a call app starts using the microphone; its description reads "When a call app starts using the microphone, offer to start recording." | Auto-detect meetings, Meeting notifications |
| Stop when the call ends | The General switch (on by default) that stops a recording started during a call once the call app stops using audio, after the Call ended countdown; never for Quick Note. Its description reads "When the call app stops using audio, stop recording after a short countdown." with the footnote "Needs the Mac's per-app audio list; without it, waits for the call app to quit." | Auto-stop, End with call |
| Open at login | The General switch that starts Silvanus when you log in; "Coming soon" for now | Launch at startup |
| Theme | The Appearance choice: System, Light, or Dark | Mode, Color scheme |
| Model | The Transcription pane's speech model, "Parakeet TDT v2, on this Mac"; and the Summaries pane's first row, the model that writes to-dos and summaries on this Mac: its name ("Gemma 4, 12B", or a chosen file's name), or "No model yet". Its footnote says where it came from: "Downloaded by Silvanus.", "The file you chose.", or "Download one below, or choose a model file of your own." | Engine, LLM, AI |
| Gemma 4, 12B / Gemma 4, small | The two models Silvanus can download, each a row in the Summaries pane with its size and which Macs it suits ("7.4 GB download. Best with 24 GB of memory or more." and "Uses about 8 GB of memory while it writes."; "2.6 GB download. Best with less than 24 GB of memory." and "Uses about 4 GB of memory while it writes.") | Large model, Default model, E2B |
| Recommended for this Mac | The mark beside the model that suits this Mac's memory: Gemma 4, 12B from 24 GB, Gemma 4, small below | Default, Best, Suggested |
| Download | The button on a model's row, and on Home's model card, that downloads it into Silvanus's models folder. While it downloads: a bar, "2.1 of 7.4 GB", and Cancel | Get, Install, Fetch |
| Cancel | On a download: stop it. What arrived is kept, and the row shows how much with Continue and Remove | Stop, Abort |
| Continue | On a download that stopped partway (Cancel, or quitting Silvanus): download the rest | Resume (that's a recording), Restart |
| Checking… | A model's row after the last byte arrives, while the file's size and checksum are checked | Verifying, Validating |
| Downloaded | A model's row once its file is on this Mac, with Remove | Installed, Ready |
| Remove | The button on a downloaded model's row (or one that stopped partway): deletes the file after asking "Remove (model)?", "This deletes the 7.4 GB file from this Mac. To use the model again, you'd download it again." | Delete, Uninstall |
| Choose… | The Summaries pane's button that picks a model file of your own (the panel is Choose a Model File) | Browse, Select |
| Use Downloaded Model | The Summaries pane's button, shown while a chosen file is in use and a downloaded model is there, that goes back to the downloaded one | Use Default, Reset, Clear |
| License / Gemma License | The Summaries pane's last row, "Gemma 4 by Google, under the Apache 2.0 license." and "GGUF files converted by Unsloth.", and its button, which opens the license | Terms, Legal |
| Model card | Home's card under Coming up until a model is in place: "Silvanus writes your to-dos and a summary after each call, on this Mac.", then "Gemma 4, 12B by Google · 7.4 GB download · Apache 2.0 license" (the model recommended for this Mac), with Download, More Options, and Not Now. It shows the download's progress, and is gone for good once there's a model | Setup, Onboarding, Wizard |
| More Options | The model card's button that opens Settings > Summaries | Advanced, Customize |
| Not Now | The model card's button that puts the card away; summaries stay off until a model is downloaded in Settings > Summaries. Also the permissions sheet's dismiss button, and the Name speakers card's, which hides the card for that meeting (its sidebar marker stays) | Skip, Dismiss, Later |
| Download failures | A model's row (or the model card) when a download couldn't finish, with Retry: "Not enough disk space. This needs (size) free, and there's (size).", "The download stopped before it finished. Check your connection, then retry.", "The file didn't arrive whole, so it was deleted. Retry to download it again.", "The download isn't available right now (error (code)). Try again later.", "Unable to save the file in the models folder." | Error, Download error |
| Couldn't save notes: (reason) | The banner over My notes when writing notes.md fails; the reason is the system's | Save error, Sync failed |
| Retry | Try the failed step again: the notes' save or a meeting's transcription, from its banner; a model's download, from its row, which picks up where it stopped; or Find Speakers, after "Speakers couldn't be told apart" | Try again, Resave |
| Tell Speakers Apart | The Settings > Speakers switch (on by default): after each call, the call audio is split into speakers on this Mac. "Splits the call audio into speakers after each call. Nothing leaves your Mac." | Diarization, Identify voices |
| Name speakers from Zoom and Meet | The Settings > Speakers switch (off by default) that notes, while recording, who the call app shows as talking. Turning it on asks macOS for Accessibility, once; the line under it reads "Allowed", or "Accessibility access is off for Silvanus." with Open System Settings… | Read the screen, Scrape |
| Saved Voices | The list in Settings > Speakers of people Silvanus can recognize, each with their name, "N meetings", and Delete. Delete All asks "Delete all saved voices?" first. Empty it reads "No saved voices". Once, if some came from an older speech model: "Some saved voices came from an older speech model and were rebuilt or removed." | Voiceprints, Voice library, Profiles |
| Remember Voices | The Settings > Speakers switch (on by default): later meetings recognize people you've named. "Voices are saved as numbers, never audio." Turning it off keeps Saved Voices | Learn voices, Voice ID |
| Delete All Saved Voices… | The Edit menu item (⌥⌘⌫) that opens Settings > Speakers and asks to delete every saved voice | Forget everyone, Clear voices |
