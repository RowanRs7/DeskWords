# Repository Guidelines

## Project Structure

桌词 is a macOS vocabulary app. Under `Sources/`, `main.swift` coordinates windows, menus, and speech. `Card.swift` draws the AppKit flashcard, and `Center.swift` implements the SwiftUI personal center. Keep navigation and review logic in `Deck.swift` and daily records in `StudyLog.swift`.

`Resources/` holds `Info.plist` and the IELTS dataset. The build bundles `ielts.json` and its ECDICT license. Keep attribution intact. `Design/` contains screenshots for the README. Exclude generated `.build/` and `*.app/` directories from commits.

## Build, Run, and Test

Use a Swift toolchain with the macOS 26 SDK or newer. Run these commands from the repository root.

- `./test.sh` compiles and runs the model tests without a graphical session.
- `./build.sh` compiles `Sources/*.swift` with a macOS 13 deployment target and applies an ad hoc signature to `桌词.app`.
- `open ./桌词.app` launches the local build.
- `./桌词.app/Contents/MacOS/DeskWords --check` exercises the UI in a graphical session and writes PNG previews to `.build/`. Rebuild first.

## Coding Style and Scope

Limit each change to the requested feature. Encapsulate state and extract shared behavior into focused types or functions. Use four spaces, UpperCamelCase for types, and lowerCamelCase for methods and properties. Follow surrounding Swift formatting. No formatter or linter is configured.

## Testing Guidelines

Before editing, identify hidden failure cases such as missing saved words, midnight rollover, or bookmark changes during review. Add regression checks for affected behavior.

Both suites use Swift `precondition` and isolated `UserDefaults` suites. Group model checks in `Tests/DeckTests.swift` with descriptive `PASS` messages. Add UI checks in `Sources/Checks.swift`. If model code moves into another file, update the explicit source list in `test.sh`. No coverage threshold is configured.

## Commits, Pull Requests, and Rollback

Commit every completed change. Name branches and commit subjects after the requirement, for example `fix/review-order` and `Preserve review order when bookmarks change`. Review the staged diff and exclude unrelated edits.

In each pull request, describe the behavior change, link relevant issues, report checks run, and attach screenshots for UI changes. Provide a rollback plan for every change. Specify the commit to revert with `git revert <commit>`, how to restore affected preferences or data, and how to verify recovery.

## Technical Diagrams

Use the `fireworks-tech-graph` skill for technical diagrams and provide both SVG and PNG when possible. Switch tools only when the user explicitly requests another format.
