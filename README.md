# Safari Bookmark Checker

A native macOS utility for reviewing bookmarks exported from Safari. It checks links, identifies redirects and duplicates, supports safe editing and deletion, and exports a cleaned Safari-compatible HTML file.

## Safe workflow

1. In Safari, export your bookmarks as an HTML file.
2. Open that exported file in Safari Bookmark Checker.
3. Check, search, and filter bookmarks. Double-click an address to open it in Safari for verification; use the Bookmark menu to edit or delete selected bookmarks.
4. Export a new file with **File > Export Cleaned File**.
5. Reopen the cleaned file in the checker and verify the result before importing it into Safari.

## Review tools

- Click the Name, Address, Folder, Status, or Last Checked heading to sort the table.
- Press Return to open the selected bookmark in Safari, Command-E to edit it, or Delete to remove it from the working copy.
- Use Command-Z and Shift-Command-Z to undo and redo edits or deletions.
- Check results and their timestamps are restored when the same exported bookmark file is reopened.
- Link checks confirm a HEAD 404 with a GET request and classify the response from its headers without downloading the whole page or file.
- After checking links, use the Delete-column checkboxes to mark any unwanted bookmarks, then click **Delete Selected**. The app asks for confirmation before changing the working copy.
- Before saving, the export review lists every edited and deleted bookmark.

The app never modifies Safari's live bookmarks or the original export. Safari adds imported bookmarks to the existing collection, so keep the original export as a backup and review the cleaned file before importing it.

## Building

Open `SafariBookmarkChecker.xcodeproj` in Xcode. Use **Product > Run** to develop, **Product > Test** to run the automated tests, or **Product > Archive** to prepare a standalone build.

The project targets macOS 15 or later and uses App Sandbox with access limited to files selected by the user and outbound network requests.

To check the HTTP probe separately, run `python3 -B Tests/run-bookmark-probe-validation.py`.
The fixture uses a loopback server and temporary build files.

## Distribution

A free Apple Account can be used for personal development and testing through Xcode. Developer ID signing and notarization for distribution to other people require active Apple Developer Program membership.

<img width="1590" height="827" alt="Screenshot 2026-09-01 at 6 18 56 PM" src="https://github.com/user-attachments/assets/2b4ea0a0-7712-4cb5-af70-25e616f701ba" />

<img width="1590" height="827" alt="Screenshot 2026-09-01 at 6 19 29 PM" src="https://github.com/user-attachments/assets/07a83b20-b0b1-4474-b517-85e0192cede9" />
