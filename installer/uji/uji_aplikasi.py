"""Menguji Sambung yang sudah terpasang lewat keyboard, seperti pengguna.

Membuka aplikasi, menjalankan perintah di terminal lokal, membuat brankas,
menyambung ke server SSH kecil di
127.0.0.1, lalu mengirim satu perintah. Selesai dengan kode 0 bila kedua
perintah benar-benar berjalan. Hanya untuk mesin uji yang belum punya brankas.

    python uji_aplikasi.py FOLDER_GAMBAR PERINTAH_BUKA...

Butuh `pip install asyncssh pyautogui pillow`.
"""

import asyncio
import base64
import io
import os
import pathlib
import subprocess
import sys
import threading
import time

import asyncssh
import pyautogui
from PIL import ImageGrab

USER, PASSWORD, PORT = "uji", "rahasia-uji", 2222
MASTER, COMMAND = "kata-sandi-uji", "echo sambung"

shots = pathlib.Path(sys.argv[1])
shots.mkdir(parents=True, exist_ok=True)
pyautogui.FAILSAFE = False
received = []
accepted = threading.Event()
ready = threading.Event()


class Server(asyncssh.SSHServer):
    def password_auth_supported(self):
        return True

    def validate_password(self, username, password):
        ok = (username, password) == (USER, PASSWORD)
        # Password uji ini bukan rahasia. Bila salah, tampilkan yang sampai.
        print("login:", username, "diterima" if ok else f"ditolak {password!r}", flush=True)
        if ok:
            accepted.set()
        return ok


async def shell(process):
    process.stdout.write("Halo dari server uji.\nuji@server:~$ ")
    while True:
        try:
            line = await process.stdin.readline()
        except (asyncssh.TerminalSizeChanged, asyncssh.BreakReceived):
            continue
        if not line:
            return
        received.append(line.strip())
        process.stdout.write(f"Perintah diterima: {line.strip()}\nuji@server:~$ ")


async def pump(reader, writer):
    try:
        while data := await reader.read(65536):
            writer.write(data)
            await writer.drain()
    except OSError:
        pass
    writer.close()


async def serve():
    ssh = await asyncssh.create_server(
        Server,
        "127.0.0.1",
        0,
        server_host_keys=[asyncssh.generate_private_key("ssh-ed25519")],
        process_factory=shell,
    )

    async def slow(reader, writer):
        # Server sungguhan tidak menjawab seketika. Bila terlalu cepat, dialog
        # pertama muncul sebelum terminal selesai mengambil fokus keyboard.
        await asyncio.sleep(1.5)
        up = await asyncio.open_connection("127.0.0.1", ssh.get_port())
        await asyncio.gather(pump(reader, up[1]), pump(up[0], writer))

    await asyncio.start_server(slow, "127.0.0.1", PORT)
    ready.set()
    await asyncio.Event().wait()


def shot(name):
    try:
        image = ImageGrab.grab().convert("RGB")
    except (OSError, subprocess.CalledProcessError) as error:
        # Layar mesin Mac di GitHub kadang hilang. Hasil uji tidak bergantung
        # pada gambar.
        print("tanpa gambar:", name, error, flush=True)
        return
    image.save(shots / f"{name}.png")
    # Salinan kecil di log, supaya kegagalan bisa langsung dilihat di sana.
    image.thumbnail((720, 720))
    small = io.BytesIO()
    image.save(small, "JPEG", quality=45)
    print("gambar:", name, base64.b64encode(small.getvalue()).decode(), flush=True)


# Mesin uji Mac Intel di GitHub jauh lebih lambat dari komputer biasa.
SLOW = float(os.environ.get("UJI_LAMBAT", "1"))


def pause(seconds):
    time.sleep(seconds * SLOW)


def mac_key(code, shift=False, command=False):
    """Menekan satu tombol di Mac.

    Kiriman pyautogui tidak menyertakan tombol pengubah, sehingga Shift
    terlewat dan Cmd tertinggal. Angka kecil di sini menandai tombol kiri.
    """
    import Quartz

    flags = 0
    if shift:
        flags |= Quartz.kCGEventFlagMaskShift | 0x2
    if command:
        flags |= Quartz.kCGEventFlagMaskCommand | 0x8
    for down in (True, False):
        event = Quartz.CGEventCreateKeyboardEvent(None, code, down)
        Quartz.CGEventSetFlags(event, flags)
        Quartz.CGEventPost(Quartz.kCGHIDEventTap, event)
        time.sleep(0.04)


def write(text):
    if sys.platform == "darwin":
        for char in text:
            code = pyautogui.platformModule.keyboardMapping[char.lower()]
            mac_key(code, shift=pyautogui.isShiftCharacter(char))
    else:
        pyautogui.write(text, interval=0.06)
    pause(1)


def press(*keys, wait=1):
    for key in keys:
        if sys.platform == "darwin":
            mac_key(pyautogui.platformModule.keyboardMapping[key])
        else:
            pyautogui.press(key)
        time.sleep(0.4)
    pause(wait)


def open_hosts():
    """Menekan Ctrl+Shift+H, atau Cmd+Shift+H di Mac."""
    if sys.platform == "win32":
        import ctypes

        # pyautogui tidak mengirim kode pindai, padahal Flutter memakainya.
        user32 = ctypes.windll.user32
        keys = [0x11, 0x10, ord("H")]
        for key, up in [(k, 0) for k in keys] + [(k, 2) for k in reversed(keys)]:
            user32.keybd_event(key, user32.MapVirtualKeyW(key, 0), up, 0)
            time.sleep(0.1)
    elif sys.platform == "darwin":
        mac_key(4, shift=True, command=True)
    else:
        pyautogui.hotkey("ctrl", "shift", "h")


threading.Thread(target=lambda: asyncio.run(serve()), daemon=True).start()
if not ready.wait(15):
    sys.exit("Server uji tidak bisa dijalankan.")
subprocess.Popen(sys.argv[2:])
pause(8)
shot("1-terbuka")
# Hasil perintah ditulis ke file, jadi terbukti dijalankan shell sungguhan.
proof = shots.resolve() / "lokal.txt"
write(f"echo terminal-lokal > {proof}")
press("enter", wait=2)
shot("2-terminal-lokal")
local = proof.exists() and b"lokal" in proof.read_bytes().replace(b"\0", b"")
print("terminal lokal:", "jalan" if local else "GAGAL", flush=True)
open_hosts()
pause(2)
shot("3-brankas")
write(MASTER)
# Tab pertama jatuh di tombol tampilkan password.
press("tab", "tab")
write(MASTER)
shot("4-master-password")
if sys.platform in ("linux", "darwin"):
    # Mesin uji Linux tidak punya keyring, dan mesin uji Mac tanpa layar
    # memiliki keychain terkunci, jadi matikan "Ingat di komputer ini".
    press("tab", "space", "tab", wait=0)
press("enter", wait=6)
shot("5-recovery-key")
# Lewati Salin kode dan centang, lalu pilih Nanti saja.
press("tab", "tab", "tab", "enter", wait=2)
shot("6-daftar-host")
write(f"{USER}@127.0.0.1:{PORT}")
press("enter", wait=4)
shot("7-identitas-server")
# Lewati Batal, lalu pilih Percaya.
press("tab", "tab", "enter", wait=3)
for attempt in range(3):
    # Seperti pengguna, ulangi bila password ditolak.
    write(PASSWORD)
    shot(f"8-password-{attempt + 1}")
    press("enter", wait=4)
    if accepted.is_set():
        break
write(COMMAND)
press("enter", wait=2)
shot("9-terminal-ssh")
print("diterima server:", received, flush=True)
sys.exit(not local or COMMAND not in received)
