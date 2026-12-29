# Mobile Files smoke checklist

Run this checklist on a physical Android phone and a physical iPhone after
`integration_test/unified_files_mobile_smoke_test.dart` passes. Use only a
fresh test library with synthetic files and clear it when finished.

- [ ] Open Files, leave it, and return. Confirm the current folder and entries
      reflect the latest ordinary directory contents without a refresh button.
- [ ] Add, rename, and delete a synthetic folder and file. Confirm each action
      and cancel each confirmation once; verify cancellation leaves the source
      unchanged.
- [ ] Copy a file into a nested folder, create the destination folder from the
      copy picker, confirm the copy, and verify both source and destination.
- [ ] Move a file into a nested folder, create the destination folder from the
      move picker, confirm the move, and verify the source is gone and the
      destination exists.
- [ ] Rename a synthetic file, use Undo, and verify the original name returns.
- [ ] Import one synthetic document through the system picker and export one
      synthetic file through the system save/share flow. Cancel each picker
      once and verify no partial operation is reported.
- [ ] Open a supported local audio fixture and verify playback starts, pauses,
      resumes, and stops. Do not use network media.
- [ ] While Files is visible, add or rename a fixture using another local
      process/app and confirm it appears automatically. Background Stroom, alter
      the fixture, resume Stroom, and confirm the list reconciles.
- [ ] Check fresh-install, granted, denied, and denied-with-don't-ask-again
      access paths where the OS presents a permission prompt. Confirm the app
      explains any blocked operation and remains usable.
- [ ] Rotate portrait to landscape and back with the keyboard closed and with
      a folder picker open. Confirm the top panel and dialogs remain usable.

Record device model, OS version, app commit, pass/fail per item, and screenshots
of the Files page, copy/move destination picker, and any permission denial.
System picker and permission behavior cannot be certified by a simulator or a
mocked platform channel.
