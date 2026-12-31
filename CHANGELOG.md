# Changelog

Version numbers follow `major.minor.patch`, for example 1.2.3. The newest
version is always at the top.

## 1.6.0

- Reconnect dropped SSH sessions automatically and keep the text on screen. The
  new shell starts fresh, so running programs only survive inside tmux or
  screen. You can turn this off in Settings.
- On Android, keep SSH sessions alive in the background, with a notification
  that has a Disconnect all button.
- Run a command every time a host connects, for example
  `tmux new -A -s work`.
- Save commands you use often in the encrypted vault and run them in any session
  with one tap or Ctrl+Shift+S (Cmd+S on Mac).
- Search the terminal output with Ctrl+Shift+F (Cmd+F on Mac), across the whole
  scrollback.
- Browse files on the server over SFTP: upload, download, rename, delete and
  create folders with Ctrl+Shift+O (Cmd+O on Mac). An interrupted upload does
  not damage the file already on the server.
- Forward ports per host: open a server's port on this device, open this
  device's port on the server, or use the server as a SOCKS5 proxy. Ports open
  again after a reconnect.
- Connect through other saved hosts (jump hosts), up to five in a row.
- Open web links from the terminal: hold Ctrl (Cmd on Mac) and click, or
  right-click for Open link and Copy link. On a phone, tap the link and choose
  Open link. Works for local and SSH sessions, also when a long address wraps
  over several lines.

## 1.5.0

- Split tabs into multiple terminal panes: side-by-side, top-and-bottom,
  3-panel, 2×2 grid, or arbitrary nested splits, with draggable dividers,
  preset layout button, pane context menu items, and keyboard shortcuts to
  split and move focus between panes.
- Show an inline session picker when splitting a pane or applying a layout
  preset so each pane can open any saved host, a quick `user@address` target,
  a local terminal, or move an already-open tab without reconnecting.
- Drag and drop tabs onto any of the four sides of a terminal pane (or into an
  empty picker pane) to combine tabs into split panes, or drag the active tab
  onto an edge to open a picker beside it, and detach any split pane back into
  its own tab with Move to new tab.
- Add a tab right-click menu with options to duplicate the tab, edit or save
  the host, close, close others, close to the right, close to the left, and
  close all. Also add Close others and Close all to the mobile session menu.
- Open the terminal right-click menu right away when pressing the mouse button,
  without dropping terminal focus.
- Ask for confirmation before closing the app window, a tab, or a split pane
  when a local foreground program or an SSH connection is still running.
- Remember the vault on Windows (Credential Manager) and Mac (Keychain) so you
  do not need to re-type the master password every time you open the app.

## 1.0.0

First release, for Ubuntu, Windows, Mac and Android.

- Save your SSH servers in an encrypted vault that opens with one master
  password.
- Create a recovery key, a backup code that opens the vault if you forget the
  master password.
- Sync the vault between devices through your own private GitHub repository.
  Everything is encrypted before it leaves your device.
- Unlock faster with your fingerprint or screen lock on Android, and with the
  login keyring on Ubuntu.
- On Ubuntu, Windows and Mac, a local terminal opens as soon as the app starts.
- Sign in with a password or private key. The server's fingerprint is checked
  on every connection.
- Open many terminal sessions at once in tabs.
- Connect quickly by typing `user@address`, without saving the server first.
- Search your servers and organize them in groups.
- Choose a light or dark look, three terminal color themes and the text size.
- Use the app in English or Indonesian.
