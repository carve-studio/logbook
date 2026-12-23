# Logbook

A keyboard-first to-do journal in the macOS menu bar, with a calendar beside the list and a focus timer. One native program without dependencies. Tasks are saved in poco, a local SQLite copy keeps it fast and usable offline.

<p align="center">
  <img src="docs/screenshots/mac-calendar.png" alt="The list of a project with a line from the selected task to its block in the calendar" width="100%">
</p>

## Highlights

- **Keyboard first.** Add, move, plan and tick tasks without the mouse. The bar at the bottom lists the keys that work at the moment.
- **Tasks and appointments side by side.** Drag a task to a time, or press B and write `fri 13 to 15`. Appointments come from the macOS calendar.
- **Agents report back.** Hand a task to Claude or Codex. Their steps, questions and results appear on the task, and the user accepts or sends back.
- **"Your turn" comes first.** The first page begins with the questions and results that wait for an answer.
- **A focus timer.** Rounds of 25 minutes, with the time left in the menu bar.
- **An iPhone app.** The same list, a calendar and the focus on the lock screen.
- **Works offline.** Everything is in a local SQLite file. Sync through poco is optional.

<p align="center">
  <img src="docs/screenshots/mac-your-turn.png" alt="Your turn: a result of an agent on top, then what agents have, then the projects" width="32%">
  <img src="docs/screenshots/mac-agent.png" alt="A task as a sheet of paper with the steps and a question of an agent" width="32%">
  <img src="docs/screenshots/mac-focus.png" alt="A running focus with 18 minutes left" width="32%">
</p>

On the iPhone the day is above the tasks. A task is dragged onto the day to plan it, or handed to an agent.

<p align="center">
  <img src="docs/screenshots/iphone-day.png" alt="The iPhone app with the day above and the inbox below" width="30%">
  <img src="docs/screenshots/iphone-plan.png" alt="A task held over the day at 14:00" width="30%">
  <img src="docs/screenshots/iphone-agent.png" alt="A task with the choice of Claude, Codex or Me" width="30%">
</p>

## Install

Needs macOS 13.

### Download

1. Download `Logbook.zip` from the [latest release](https://github.com/carve-studio/logbook/releases/latest) and open it.
2. Move `Logbook.app` to the Applications folder and open it.
3. macOS blocks the first start, because the app is not notarized by Apple. Open System Settings, Privacy & Security, and choose "Open Anyway".

The command for agents needs one more step:

```bash
mkdir -p ~/.local/bin && ln -sfn /Applications/Logbook.app/Contents/MacOS/Logbook ~/.local/bin/logbook
```

The agent skill is the folder `skill` in this repository. The download has no key taps.

### Build

Needs the Xcode command line tools.

```bash
git clone https://github.com/carve-studio/logbook.git
cd logbook
./build.sh install
```

This installs `/Applications/Logbook.app`, links the `logbook` command into `~/.local/bin` and links the agent skill into `~/.claude/skills` and `~/.agents/skills`. Quit a running Logbook first.

## Pages

One page is open at a time. The icons in the left margin are all projects, the inbox and each project. A line runs from the open icon to the selected line.

- **All** begins with the tasks that wait for the user: a question or a result of an agent. Below stands what agents have, then each project as one line with a point for every other open task. Without anything to answer it carries the name of the day.
- **A project** lists its tasks.
- **A task** opens as a sheet of paper with its description, files, the reports of an agent and its subtasks.

A hollow point is a task, a filled point has a time in the calendar, and a pie is the running focus. A project shows its first letter until a right click on it picks one of twelve icons.

## Keys

Control-Command-L shows or hides Logbook from any app.

The bar at the bottom has two states. Esc switches between them.

**Writing** (light bar)

| Key | Action |
| --- | --- |
| Enter | Add the task to the open page. On All it goes to the inbox. Inside a task it adds a subtask |
| Tab, Shift-Tab | Turn to the next or previous page. Inside a task, write in its first or last text |
| `# Name`, Enter | Add a project |
| `/words` | Search open and archived tasks |
| Esc, ↑ | Act on lines |

After a `#` or a `/` the bar says what it does, and the line runs to it from the place in the margin where the text lands.

**Acting** (dark bar)

| Key | Action |
| --- | --- |
| 1 to 9, ↑ ↓ | Select a line. The digit stands left of it, past nine lines the digits follow the selection |
| Tab, Shift-Tab | Turn the page. Inside a task, write in the selected or the last text |
| X or Space | Done, or restore from the archive |
| E or Enter | Edit in place |
| M, then 0 to 9 | Move to a project, 0 is the inbox |
| Option-↑ ↓ | Reorder |
| Delete | Delete. Tasks of a deleted project go to the inbox |
| → | Open the project, then the task on its sheet of paper |
| ← | Close the task, then go back to All |
| Option-→ ← | On All, unfold or fold all projects |
| D | Describe on the sheet of the task. Shift-Enter starts a new line |
| F, ⌘V or a drop | Add files. Logbook keeps its own copies |
| ↓, then Space | Go to the files, show the Finder preview. Enter opens, Delete removes |
| B | Block time, such as `fri 13 to 15`. An empty time removes the block |
| Shift-↓ ↑ | Make the block 15 minutes longer or shorter |
| P | Start or stop a focus |
| K | Open or close the calendar |
| T | Act on the calendar, see below |
| V | Show one, two or three days |
| H | Hand the task over to Claude or Codex, or keep it. ← → choose, Enter confirms and copies the text to paste there |
| C | Copy the whole task for any agent |
| Shift-C | Copy only its files |
| R | Answer the question of an agent, or send its result back with what should change |
| S | Open the task to write its subtasks |
| W | Let a subtask wait until every subtask before it is done |
| ? | All keys |
| A | Archive everything ticked |
| L | Open or close the archive |
| Z, Shift-Z | Undo, redo |

**Editing in place**

Task names, subtasks, descriptions and the name of an open project are edited where they stand. A click on the text puts the cursor at that letter. On an open task without a description, a click on its empty lines starts one.

| Key | Action |
| --- | --- |
| Enter, or a click elsewhere | Keep the text |
| Tab, Shift-Tab | Keep it and go to the next or previous text. After the last one comes the bar |
| Esc | Discard the change |

A click beside the text selects the line. A double click on a task or a subtask opens it on its sheet of paper, and a click on the line above the sheet leads back. A click on a point ticks the task. A click on a project opens it, and a click on blank space returns to the bar. A click on blank space in the left margin goes one step back: from a subtask to its task, to the project, to All.

A ticked task turns gray and is struck out with one hand-drawn line, so its text stays readable.

The dark bar lists every key that works at the moment. Swipe or turn the wheel over it to see the rest. The keys used most come first, recent use counts more, and the list and the calendar learn apart.

Animations take 150 to 250 ms, the line through a ticked task 500 ms, the window 400 ms when the calendar opens or closes, and never hold up a key. The sheet of a task uncrumples out of its line in 380 ms and crumples back into it in 320 ms. They are off when Reduce motion is on in the macOS accessibility settings.

Every action answers with a key tap. Typing and changes from outside are silent. The clips are WAV files in `assets/sounds`, named like `tick-1.wav`. They are not part of the repository, and without them the app has no key taps.

A drag on blank space or a heading moves the window. The menu bar icon attracts it: from a hand's width away it reels the window in, and letting go there docks it. A liquid bridge shows the pull. Dragging on tears the window off again. A docked window closes when another app is used, a free one stays.

A right click on the menu bar icon detaches the window, keeps it on top, turns the sounds off, picks the calendar for blocks and the calendars to show, and sets the lengths of a focus.

## Calendar

The icon at the top right opens the day beside the list. Grey blocks are appointments from the macOS calendar, black blocks are tasks. All-day events are not shown.

A click selects an appointment or a block. T does the same from the keyboard and starts at the time of the selected task, or at now.

| Key | Action |
| --- | --- |
| ↑ ↓ | The entry before or after |
| ← → | The day before or after |
| N | New entry. It is a task with a time, on the open page |
| E or Enter | Rename |
| B | Write another time |
| Option-↑ ↓ | 15 minutes earlier or later |
| Option-← → | A day earlier or later |
| Shift-↑ ↓ | 15 minutes shorter or longer |
| D | Duplicate |
| Delete | Delete an appointment, or take the time of a task away. The task stays |
| M | Make a task of an appointment |
| X, P | Tick or focus the task of a block |
| O | Open in the macOS calendar app |
| T | Now |
| Z, Shift-Z | Undo, redo |
| Esc | Back to the list |

- Drag over free time, or double click it, to make a new entry.
- A right click on an entry offers the same actions.
- A change of a repeating appointment only touches the selected one. Undo brings a deleted one back as a single appointment.
- A meeting with others cannot be moved here. Delete asks for a second press, and undo does not bring it back.
- Calendars without write access stay as they are.
- V or a right click on the days switches between one, two and three days. Logbook remembers the choice.
- Swipe sideways to turn the days. They follow the fingers and come to rest on a whole day.
- A click on a date goes back to today.
- Drag a task to a time to block one hour. Drag a block or an appointment to move it, or its top or bottom edge to change its length. Blocks snap to 15 minutes, and Esc cancels a drag.
- Drag a block back to the list to remove its time.
- Drag an appointment to the list to make a task of it. It goes to the open page, or to the project under the pointer. The appointment stays in the calendar.
- Rest the pointer on an appointment or a block to see its whole title and time.
- A double click on an appointment or a block opens it in the macOS calendar app.
- A task that is done ends its running block at that moment. A block that has not begun is removed. Undo brings both back.
- A right click on the days or on the calendar icon picks which calendars to show. A new calendar shows until it is turned off.
- The first block asks where to save blocks: a new calendar, an existing one, or nowhere.
- A block that is moved or deleted in another calendar app changes in Logbook too. The task itself stays.

macOS asks once for access to the calendar. Without access the blocks stay in Logbook.

## Focus

P starts a round of 25 minutes for the selected task. A task without a current block gets one.

- Space pauses, skips a break and starts the next round. A pause makes the block longer.
- A break lasts 5 minutes. After four rounds it lasts 15.
- The next round waits for Space after a break.
- X ends the task, the round and the block. P stops the focus and leaves the task open.
- The menu bar icon shows the time that is left. Quitting Logbook ends the focus.

## Agents

H notes who gets the task and copies it: title, project, description, file paths and a listener ID such as `LB-7K3F`. Nothing starts by itself, the text has to be pasted to the agent. C copies the same without naming an agent. An agent that gets this text reports back with `logbook status`, `ask` and `result`. The ID only opens this one task.

One icon on the task shows the state. The color shows the agent: orange for Claude, blue for Codex, grey for others.

| Icon | State |
| --- | --- |
| Ring | Copied, no report yet, or silent for 30 minutes |
| Pulsing dot | Working |
| Question mark | Waits for an answer. `logbook ask` prints it to the agent |
| Check | Handed in a result. X accepts it and ticks the task, R sends it back |

The line below the task shows what the agent said last. A question or a new result puts a dot on the menu bar icon.

### Subtasks

A task can hold subtasks, one level deep. The user adds them with S or Enter inside the task, an agent with `logbook sub`. A task with subtasks shows its progress after its title, such as `2/5`.

- Each subtask has its own listener ID, its own sign and its own questions. Several agents work on one task at once this way.
- A subtask starts at once, side by side with the others. After W it waits until every subtask before it is done, and stays grey until then. This makes stages: two parallel subtasks, then one that waits for both.
- A result on a subtask ticks it. The task itself still waits for the user.
- `logbook steps` lists the subtasks with their listener IDs and whether each is ready, working, asking, waiting or done.
- Subtasks are archived, restored and deleted with their task.

## iPhone

The iPhone app shows the same list. It needs iOS 18 and Xcode to install.

1. Open `ios/Logbook.xcodeproj` in Xcode.
2. Choose a team under Signing & Capabilities. A free Apple ID works, the app then has to be installed again after seven days.
3. Connect the iPhone and press Run.
4. In the app, touch "Connect to poco" and sign in with the account of the Mac app.

The week stands at the top, the tasks below. The black seam between them is a handle: closed it shows the tasks, half open both, pulled down the whole day.

| Touch | Action |
| --- | --- |
| The point of a task | Done, or restore from the archive |
| A task | Open it as a sheet of paper |
| The seam | Pull it or touch it to open and close the days |
| Hold and drag a task | Onto the days to block an hour, onto a date for another day, onto an icon in the margin for another project. Inside a project it also reorders |
| Swipe a task | Done to the right, a time and delete to the left |
| "New task" | Write. Below the text are the project, a time, a description and files |
| An icon in the margin | "Your turn", the inbox or one project. The plus makes a project |
| The name of an open project | Rename it, choose its icon, tick all its tasks or delete it |
| Swipe the bar, the title or blank space sideways | Turn to the next or previous page, in the order of the margin |
| Swipe right from the margin | Back to "Your turn" |
| Touch blank space | Keep an edit, hide the keyboard |
| Pull the list down | Sync with poco |
| `#` and `/` in the bar | New project, search open and archived tasks |
| The arrow in the bar | Undo. Hold it for redo |
| The circle at the top right | The state of poco. It is filled when everything is saved |

"Your turn" sorts by who has to act next: questions and results first, then what agents have, then what nobody has.

The sheet holds the description, subtasks, times, files and what the agent writes. A touch on a subtask changes its text and offers its own sheet, a focus, waiting, moving and deleting. The two lines at its end reorder it. Below the sheet "Give it to" picks Claude, Codex or "Me". The bar has the next step: hand over, answer, accept or send back, or a focus for a task of one's own. Everything else is under the three points. A touch beside the sheet closes it.

Everything in the list is shared through poco, also descriptions, subtasks, times, files, project icons and agent reports. Changes from another device appear within a second or two while the app is open. The app works offline and sends changes later.

iOS stops apps in the background, so a closed app catches up when it opens. Folded projects stay on each device.

Files, photos and a copied picture can be added to a task. A touch on a time opens it in the calendar. "Hand over" copies the task with its listener ID, and it has to be pasted to the agent. For the files, the agent asks for the paths on the Mac with `logbook brief`.

### Calendar on the iPhone

iOS asks for access to the calendar when the seam opens for the first time. A thin line right of one day shows when agents worked, and where a question or a result came.

| Touch | Action |
| --- | --- |
| "Plan" on a task | Touch a time in the days to block one hour, or write one such as `fri 13 to 15` |
| An entry | Select it. The bar then offers what it can do, and "make a task" for an appointment |
| Hold and drag an entry | Move it. On an end of the selected entry it changes the length |
| Hold and drag free time | Make a new entry. The plus below the whole day does the same |
| Swipe sideways | Turn the days, or the weeks in the row of dates |
| The name of the month | Back to today |
| The columns at the top right | One, two or three days, and which calendars to show |

The iPhone changes appointments in its own calendar. It never writes blocks there, so no block appears twice. The Mac app writes them, also those that were made on the iPhone.

### Focus on the iPhone

"Focus" on a task starts a round, with the rules and lengths of the Mac app. The pie at the top right leads back to it. The lock screen and the Dynamic Island count down the round and then the break. A notification tells about the end of both, and a round goes on when iOS ends the app. Each device has its own focus, only the block is shared.

## Command line

`logbook help` lists the commands. Agents use the same commands through [`skill/SKILL.md`](skill/SKILL.md).

## Data

Tasks are saved in [poco](https://poco.carve-studio.de), in the tables `logbook_aufgaben`, `logbook_projekte` and `logbook_details`. `~/Library/Application Support/Logbook/logbook.sqlite3` is the local copy. It answers every key at once and works offline.

To connect, right click the menu bar icon and choose "Connect to poco…". poco opens in the browser and asks for permission. The first connection creates the tables and uploads the existing list. Until then everything stays in the local file.

The app saves a change at once. While the window is visible it asks poco for changes every second, after two quiet minutes every three seconds, and every 15 seconds in the background. The same menu shows the state and how many changes are waiting.

- Edits to different fields of a task are merged. If both sides change the same field, the edit from Logbook wins.
- A task deleted on either side is deleted on the other.
- Descriptions, subtasks, blocks, files, project icons and agent reports are in the table `logbook_details`, one row each. Folded projects are not sent to poco.
- Files are in `~/Library/Application Support/Logbook/Files`, and poco holds a copy of each. A file of up to 100 MB is available on all devices. One over 7.5 MB goes to poco in pieces, beside the sync. The iPhone loads such a file when it is touched, another Mac at once. A file over 100 MB stays on its device and shows only its name elsewhere. A day after a task is archived, the Mac takes the references to its files out of poco and keeps the originals. They go there again when the task comes back. poco itself does not delete any content yet.
- Two Macs with one account would both write the planned times into their calendar.
- The file of a deleted task stays there until the next start of the app, so undo can bring it back. Then the Mac moves it to the Trash. The iPhone removes it, and also large files that were loaded over 30 days ago.
- The access token is in the macOS keychain. `./build.sh identity` creates a signing certificate in the login keychain, once per Mac. Later builds use it and keep their calendar and keychain permissions. Without it, macOS asks again after every update.

`LOGBOOK_DB` points the app and the command at another file, `LOGBOOK_POCO` at another poco.

## Development

| Path | Content |
| --- | --- |
| `Sources/Store.swift` | SQLite, all writes, undo |
| `Sources/Blocks.swift` | Blocks of time, reading a written time |
| `Sources/Focus.swift` | The focus timer |
| `Sources/Calendars.swift` | The calendars of macOS and iOS |
| `Sources/Diary.swift` | The days beside the list |
| `Sources/Details.swift` | Descriptions, files, agents |
| `Sources/Sync.swift` | What still has to be sent, merging what comes back |
| `Sources/Poco.swift` | Connecting to poco, sending and fetching |
| `Sources/Switch.swift` | What each key does |
| `Sources/Motion.swift` | Timings and sliding rows |
| `Sources/Crumple.swift` | The shader that crumples a sheet, for the Mac and the iPhone |
| `Sources/Drag.swift` | Dragging the window, the pull of the menu bar icon |
| `Sources/Bridge.swift` | The shader for the bridge between icon and window |
| `Sources/Sound.swift` | Picks and plays the sounds |
| `Sources/App.swift` | Menu bar, window, list, bar |
| `Sources/Views.swift` | Colors, rows, the sheet, margin, the line, the focus page |
| `Sources/CLI.swift` | The `logbook` command |
| `Sources/Hand.swift` | Colors, icons and the pen line, for the Mac and the iPhone |
| `ios/Logbook/Journal.swift` | What the iPhone shows and what a touch does |
| `ios/Logbook/JournalView.swift` | Seam, margin, list and bar of the iPhone |
| `ios/Logbook/Planner.swift` | What a touch does in the calendar and the focus of the iPhone |
| `ios/Logbook/DaysView.swift` | The days of the iPhone |
| `ios/Logbook/FocusView.swift` | The focus of the iPhone, the icons at the top right |
| `ios/Logbook/Reminder.swift` | Notifications of the focus |
| `ios/Logbook/Live.swift`, `ios/Widget`, `ios/Shared` | The countdown on the lock screen |
| `ios/Logbook/SheetView.swift` | An open task on the iPhone |
| `ios/Logbook/Drawing.swift` | Font and shapes of the iPhone |
| `ios/Logbook/LogbookApp.swift` | Start, background and sign-in of the iPhone |

The iPhone app also compiles `Store`, `Sync`, `Poco`, `Details`, `Blocks`, `Focus`, `Calendars`, `Hand` and `Crumple` from `Sources`. These files must not import Cocoa outside of `#if os(macOS)`.

`./build.sh test` sends key and pointer events through the real window against a temporary database. `tests/calendar` covers the calendar and the hints, `tests/main.swift` the rest. Both run side by side in the background. `./build.sh test FOLDER` also writes pictures of each state.

`LOGBOOK_POCO=http://localhost:3000 ./build.sh test` also runs the whole exchange against a local poco. It creates a test account there.

`./build.sh release` builds `build/Logbook.zip`, the download for Apple silicon and Intel.

`./ios/test.sh` tests the model of the iPhone app. `./ios/pictures.sh FOLDER` draws its pages as pictures through Mac Catalyst. Neither needs a simulator.

The typeface is [Shantell Sans](https://github.com/arrowtype/shantell-sans), licensed under the SIL Open Font License in `assets/fonts/OFL.txt`.

## License

Logbook is licensed under the [MIT License](LICENSE). The typeface in `assets/fonts` keeps its own license, see above.
