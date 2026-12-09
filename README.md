# LifeLoop

**Focus. Move. Learn. Repeat.**

LifeLoop is a native macOS app for focus, healthy work habits, and study. Timers, tracking, and goal calculations run offline. LifeLoop stores routines, preferences, and history on your Mac.

The default SwiftData store is `~/Library/Application Support/LifeLoop.store`. CloudKit sync is disabled. JSON and CSV exports are saved to the location you choose. Keep personal exports outside the project folder, especially if you rename them.

## Build and run

Use Xcode 16 or newer on an Apple Silicon Mac running macOS 15 or newer. Open `LifeLoop.xcodeproj`, select the **LifeLoop** scheme and **My Mac**, then choose **Product → Run**. Run the Swift Testing suite with **Product → Test**.

Run the same build and tests from Terminal.

```sh
xcodebuild -project LifeLoop.xcodeproj -scheme LifeLoop \
  -configuration Release -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/DerivedData build

xcodebuild -project LifeLoop.xcodeproj -scheme LifeLoop \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/DerivedData -parallel-testing-enabled NO test
```

If `xcode-select` points to the standalone command-line tools, prefix those commands with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. Local builds use ad-hoc signing. To distribute the app or deploy a consistently signed copy, configure your own signing team and distribution identity in Xcode.

## Using LifeLoop

| Page | What you can do |
| --- | --- |
| **Today** | Start a focus session, check your next step, log a usual activity amount with one click, and customize the daily cards. |
| **Focus** | Switch between Pomodoro, short breaks, long breaks, and unlimited focus. Choose the category, learning subject, posture, and soundscape. Open the floating timer or finish and log a session early. |
| **Routines** | Run the included Workday Loop or make your own. Set timed focus steps and activities, choose whether to repeat or advance automatically, omit optional steps, and pick workdays and a local start time. |
| **Health** | Complete, postpone, or skip reminders. Set daily goals and quick-log amounts, create custom activities, edit past entries, and manage fasting schedules and meals. |
| **Learning** | Create subjects and categories, log study manually or with a focus session, and review daily, weekly, and monthly goals and streaks. |
| **Goals** | Set a measurable target and deadline, track your daily pace, schedule a reminder, and review or undo AI planner changes. |
| **Statistics** | Switch among day, week, month, and year. Inspect focus, work, learning, fasting, or activity charts, records, and the 52-week heatmap. |
| **Settings** | Set timer lengths and goals, configure reminder intervals and audio, disable fasting, enable launch at login and notifications, or export your data. |

Click the menu bar countdown to see today’s study time, focus sessions, movement, and goal progress. You can also control the timer, log water, answer a health reminder, or open the main or floating window. Enable macOS alerts from **Settings → System and data**. A scheduled routine starts when LifeLoop is running at the scheduled time and the timer is available. Fasting opens and closes its eating window independently of focus. When a scheduled focus expires during sleep or while the app is closed, LifeLoop records it at its original deadline and begins any automatic follow-up when the app resumes.

Use **⇧⌘Space** to start, pause, or resume, **⇧⌘→** to skip, **⇧⌘L** to log water, **⇧⌘T** to float the timer, **⌘1** for Today, **⌘2** for Focus, and **⌘,** for Settings. These shortcuts are available while LifeLoop is the active app.

Completed learning focus sessions contribute to both the overall focus total and the learning breakdown from one history entry. Manual study adds to learning. Working hours count focus in the Work category. Activity steps and reminders require explicit confirmation to add their quantities to history. The CSV contains history rows and the JSON includes history plus settings and current state. Focus, learning, and fasting durations are stored in seconds. Activity quantities use the unit of their activity.

## Smart goals and the AI planner

In **Goals**, choose a measure, total, start date, and inclusive deadline. A 30-hour study goal over 10 days starts at three hours per day. Your daily target uses progress before today to set the pace. As you log progress, LifeLoop updates the projected pace for the days after today. Goal and one-time reminders respect notification hours and wait for a pause or break in focus while LifeLoop is running.

The OpenAI planner is off by default. In **Settings → OpenAI planner**, save an API key to macOS Keychain and choose your model. LifeLoop defaults to **GPT-6 Luna**. Choose **Require approval** or **Apply within limits**, then use **Goals → Review my plan**. Optional automatic reviews run at most once per local day after a substantial pacing difference or an uninterrupted hour of logged focus. The planner can adjust today’s pace, update future Pomodoro lengths, or schedule reminders within the limits you set. Review the reasons and undo applied changes from **Goals**. AI reviews send a limited activity and planner snapshot to OpenAI.

## Architecture

- **Core** contains the timestamp-based focus and routine engines, reminder rules, activity and learning entry creation, fasting state, and calendar analytics. It depends on Foundation.
- **Services** coordinates state transitions, stores state and history in one SwiftData transaction, streams local loops with AVFoundation, and handles notifications, wake events, and launch at login with Apple frameworks.
- **UI** supplies SwiftUI windows and editors, a MenuBarExtra, and Swift Charts. AppKit handles window occlusion, floating window behavior, and save panels.
- **LifeLoopTests** covers clock accuracy, pauses, deadline recovery from disk, routine transitions and scheduling, reminder outcomes, history edits, fasting, learning totals, export, and audio decoding.

LifeLoop schedules one task for its next deadline. Visible timers sample the current date for display. The menu bar countdown updates only while its timer is running and the setting is enabled. Missing callbacks while the Mac sleeps do not change the saved deadline. A pause keeps completed active time and its segments across restarts.

## Soundscape credits

LifeLoop bundles compressed loops with the fades and silent endings trimmed and the loop boundaries crossfaded. To regenerate the audio and app icon, download the original MP3 files from the links below, place them in `LifeLoop/Audio/Sources` using the filenames in `Scripts/generate_assets.py`, and run that script on macOS with Python, NumPy, Pillow, and `afconvert`. A normal build uses the prepared loops and requires no downloads or generator dependencies.

- **Rain and Thunder** by JuliusH. [Recording](https://pixabay.com/sound-effects/nature-rain-and-thunder-nature-sounds-7803/)
- **Forest Ambience**, published as *Nature Forest Sound* by SoundReality. [Recording](https://pixabay.com/sound-effects/film-special-effects-nature-forest-sound-537925/)
- **Nature at the Lake** by StoneyWaters, supplied in the freesound_community edition. [Pixabay recording](https://pixabay.com/sound-effects/nature-nature-at-the-lake-17890/) · [Freesound original](https://freesound.org/people/StoneyWaters/sounds/445095/)

The source pages document the license for each recording. [Pixabay Content License](https://pixabay.com/service/license-summary/)


## Performance verification

Instruments 27.2 measurements from the arm64 Release build on an Apple M1 MacBook Pro running macOS 27.2.1.

| Scenario | Measurement |
| --- | --- |
| Activity Monitor, Today open and idle for 16 seconds | 43.4 MiB peak physical footprint, 0.02% average CPU, 0.16% peak sampled CPU |
| Activity Monitor, running a focus timer with ambient audio for 14 seconds (earlier soundscape build) | 49.1 MiB peak physical footprint, 6.74% average CPU |
| App Launch, warm relaunch | 0.40 seconds from system interface initialization through initial frame rendering |
| App Launch, first profiled launch | The first frame fell outside the three-second recording window. The sub-second target was verified on the warm relaunch. |

For a repeatable local measurement, select **Product → Profile** in Xcode and use **Activity Monitor** or **App Launch**. Use the Activity Monitor **Memory** column for physical footprint. You can point a profiling run at a separate SwiftData database by setting `LIFELOOP_STORE_PATH` to an absolute path in an existing directory.
