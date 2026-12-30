## How to install

| System | File | Requires |
| --- | --- | --- |
| Ubuntu | `Sambung-Ubuntu.deb` | Ubuntu 22.04 or later, 64-bit Intel/AMD |
| Windows | `Sambung-Windows.exe` | Windows 10 or 11, 64-bit |
| Mac | `Sambung-Mac.dmg` | macOS 12 or later, Apple silicon or Intel |
| Android | `Sambung-Android.apk` | 64-bit ARM phone or tablet |

**Ubuntu.** Run `sudo apt install ./Sambung-Ubuntu.deb` in your downloads
folder. Sambung then appears in the applications menu.

**Windows.** Open the `.exe` file and follow the steps. No administrator rights
are needed. The installer is not digitally signed yet, so Windows may show
"Windows protected your PC". Choose **More info**, then **Run anyway**.

**Mac.** Open the `.dmg` file and drag Sambung to the Applications folder. The
app is not notarized by Apple yet, so your Mac will block it the first time you
open it. Go to **System Settings > Privacy & Security**, scroll down and choose
**Open Anyway**. You only need to do this once.

On Macs with an Intel processor, the app and the local terminal were tested,
but connecting to a server over SSH has not been confirmed yet and may have
problems. If it does not work for you, please
[open an issue](https://github.com/gmbelart/sambung/issues).

**Android.** Open the `.apk` file and allow installs from your browser or file
manager when asked.

To update, install the new version over the old one. Your vault is kept, even
if you uninstall the app on Ubuntu, Windows or Mac.
