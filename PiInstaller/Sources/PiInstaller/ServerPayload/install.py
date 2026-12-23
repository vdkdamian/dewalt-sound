"""Runs under sudo via SSH. stdout is a line-based protocol, stdin carries only the gzip payload."""
import base64
import socket
import fcntl
import gzip
import hashlib
import json
import os
from pathlib import Path
import platform
import pwd
import re
import secrets
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import urllib.request

CONFIG = Path("/etc/dewalt-sound-server")
BINARY = Path("/usr/local/bin/dewalt-sound-server")
UNIT = Path("/etc/systemd/system/dewalt-sound-server.service")
AVAHI = Path("/etc/avahi/services/dewalt-sound.service")
SERVICE = UNIT.name
ACCOUNT = "dewalt-sound"


class InstallError(Exception):
    pass


def run(*args, check=True, timeout=90):
    return subprocess.run(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL, timeout=timeout, check=check).returncode


def stage(name):
    print("STAGE " + name, flush=True)


def config_token(path):
    if not path.exists():
        return secrets.token_hex(32)
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_uid != 0 or info.st_mode & 0o077:
        raise InstallError("Existing configuration must be a private root-owned file.")
    fields = {}
    for line in path.read_text().splitlines():
        if line.strip() and not line.lstrip().startswith("#") and "=" in line:
            key, value = line.split("=", 1)
            fields[key.strip()] = value.strip()
    token = fields.get("API_TOKEN", "")
    if (fields.get("HOST") != "0.0.0.0" or fields.get("PORT", "8080") != "8080"
            or not re.fullmatch(r"[a-zA-Z0-9._~+/=-]{1,512}", token)):
        raise InstallError("Custom server configuration found. Use Connect to Server instead.")
    return token


def receive(stream, path, manifest):
    expected = int(manifest["size"])
    digest = hashlib.sha256()
    with path.open("wb") as target:
        while expected:
            chunk = stream.read(min(expected, 65536))
            if not chunk:
                raise InstallError("Transfer interrupted. Reconnect and retry.")
            target.write(chunk)
            digest.update(chunk)
            expected -= len(chunk)
    if digest.hexdigest() != manifest["checksum"]:
        raise InstallError("Package checksum mismatch. Rebuild the app and retry.")


def replace(path, source, mode):
    fd, temp = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as output:
            if isinstance(source, Path):
                with source.open("rb") as stream:
                    shutil.copyfileobj(stream, output)
            else:
                output.write(source.encode())
            os.fchmod(output.fileno(), mode)
            os.fsync(output.fileno())
        os.replace(temp, path)
    finally:
        Path(temp).unlink(missing_ok=True)


def healthy(token):
    client = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    for _ in range(25):
        try:
            request = urllib.request.Request("http://127.0.0.1:8080/radio/session", data=b"{}",
                                             headers={"Authorization": "Bearer " + token,
                                                      "Content-Type": "application/json"})
            with client.open(request, timeout=2) as response:
                if "connection" in json.load(response):
                    return True
        except (OSError, ValueError):
            pass
        time.sleep(1)
    return False


def activate(folder, executable, manifest, token):
    backups = {}
    for path in [CONFIG, UNIT, AVAHI, BINARY]:
        if path.is_symlink() or (path.exists() and not path.is_file()):
            raise InstallError("Unexpected installation path. Existing files were left untouched.")
        if path.exists():
            backup = folder / (path.name + "-" + str(len(backups)))
            shutil.copyfile(path, backup)
            backups[path] = (backup, stat.S_IMODE(path.stat().st_mode))
    active = run("systemctl", "is-active", SERVICE, check=False) == 0
    enabled = run("systemctl", "is-enabled", SERVICE, check=False) == 0
    if not active:
        try:
            with socket.socket() as probe:
                probe.bind(("0.0.0.0", 8080))
        except OSError:
            raise InstallError("Port 8080 is already in use on this Pi.")
    try:
        if CONFIG not in backups:
            replace(CONFIG, "HOST=0.0.0.0\nPORT=8080\nRADIO_AUTO_CONNECT=true\n"
                    "RADIO_RELEASE_TIMEOUT=300\nAPI_TOKEN=" + token + "\n", 0o600)
        replace(BINARY, executable, 0o755)
        replace(UNIT, manifest["unit"], 0o644)
        replace(AVAHI, manifest["avahi"], 0o644)
        run("systemctl", "daemon-reload")
        run("systemctl", "enable", SERVICE)
        run("systemctl", "restart", SERVICE)
        stage("Checking the server connection")
        if not healthy(token):
            raise InstallError("Server startup failed. Check the Pi service log and retry.")
    except Exception:
        run("systemctl", "stop", SERVICE, check=False)
        if not enabled:
            run("systemctl", "disable", SERVICE, check=False)
        for path in [CONFIG, UNIT, AVAHI, BINARY]:
            if path in backups:
                replace(path, *backups[path])
            else:
                path.unlink(missing_ok=True)
        run("systemctl", "daemon-reload", check=False)
        if active:
            run("systemctl", "start", SERVICE, check=False)
        raise


def install(manifest):
    stage("Checking Raspberry Pi OS")
    model = Path("/proc/device-tree/model")
    if (platform.machine() != "aarch64" or not model.exists() or b"Raspberry Pi" not in model.read_bytes()
            or not Path("/run/systemd/system").is_dir() or not Path("/etc/debian_version").exists()):
        raise InstallError("Use Raspberry Pi OS Lite 64-bit on a Raspberry Pi.")
    if subprocess.check_output(["dpkg", "--print-architecture"]).strip() != b"arm64":
        raise InstallError("Flash the 64-bit edition of Raspberry Pi OS.")
    if int(Path("/etc/debian_version").read_text().split(".")[0]) < 12:
        raise InstallError("Raspberry Pi OS Bookworm or newer is required.")
    if shutil.disk_usage("/var/tmp").free < 512 * 1024 * 1024:
        raise InstallError("Free at least 512 MB on the Pi and retry.")
    token = config_token(CONFIG)
    with tempfile.TemporaryDirectory(dir="/var/tmp") as tmp:
        folder = Path(tmp)
        package = folder / "server.gz"
        executable = folder / "server"
        print("READY", flush=True)
        receive(sys.stdin.buffer, package, manifest)
        stage("Verifying the server package")
        with gzip.open(package, "rb") as source, executable.open("wb") as output:
            shutil.copyfileobj(source, output)
        executable.chmod(0o755)
        stage("Installing Bluetooth and network services")
        os.environ["DEBIAN_FRONTEND"] = "noninteractive"
        curl = "libcurl4t64" if int(Path("/etc/debian_version").read_text().split(".")[0]) >= 13 else "libcurl4"
        packages = ["bluez", "rfkill", "dbus", "avahi-daemon", "ca-certificates", curl, "libstdc++6", "zlib1g"]
        try:
            run("apt-get", "-o", "Acquire::Retries=2", "update", timeout=300)
            run("apt-get", "-o", "DPkg::Lock::Timeout=120", "install", "-y",
                "--no-install-recommends", *packages, timeout=420)
        except subprocess.SubprocessError:
            raise InstallError("Package installation failed. Check the Pi’s internet connection and retry.")
        if b"not found" in subprocess.check_output(["ldd", str(executable)]):
            raise InstallError("A required runtime library is missing. Check the Raspberry Pi OS version.")
        stage("Setting up automatic startup")
        try:
            account = pwd.getpwnam(ACCOUNT)
            if account.pw_uid == 0 or account.pw_dir != "/var/lib/dewalt-sound-server":
                raise InstallError("An unrelated dewalt-sound user exists. Installation stopped.")
        except KeyError:
            run("useradd", "--system", "--user-group", "--home", "/var/lib/dewalt-sound-server",
                "--shell", "/usr/sbin/nologin", ACCOUNT)
        # A fresh Raspberry Pi OS image can boot with Bluetooth soft-blocked.
        # systemd-rfkill keeps the unblocked state across reboots.
        run("rfkill", "unblock", "bluetooth", check=False)
        run("systemctl", "enable", "--now", "bluetooth", "avahi-daemon")
        run("systemctl", "start", "dbus")
        activate(folder, executable, manifest, token)
    print("TOKEN " + token, flush=True)


if __name__ == "__main__":
    os.umask(0o077)
    try:
        with open("/run/dewalt-sound-install.lock", "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            install(json.loads(base64.b64decode("__MANIFEST__")))
    except BlockingIOError:
        print("FAIL Another installation is running. Please wait.")
        sys.exit(1)
    except InstallError as error:
        print("FAIL " + str(error))
        sys.exit(1)
    except Exception:
        print("FAIL The Pi could not complete this step. Check the OS and retry.")
        sys.exit(1)
