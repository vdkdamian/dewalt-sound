# DeWalt Sound

Open `DeWalt Sound.xcodeproj` in Xcode 27. Xcode fetches
[dewalt-sound-kit](https://github.com/vdkdamian/dewalt-sound-kit) from GitHub. Build the **DeWalt Sound** scheme. On iOS it embeds
the LiveRadio widget extension. The simulator needs no signing settings.

To run on a device, create `Signing.local.xcconfig` next to `Signing.xcconfig`
with your own team and bundle identifier. Git ignores this file, and the app
and widget both use it:

```
DEVELOPMENT_TEAM = YOUR_TEAM_ID
APP_BUNDLE_IDENTIFIER = com.yourname.DeWaltSound
```

Set these in the file, not under **Signing & Capabilities**, because Xcode
writes changes made there to the shared project. Background Live Activity
updates also need the server to use the same identifier. See the APNs section
of the [server README](../dewalt-sound-server/README.md).

## First connection

- **Bluetooth** starts the iPhone's own BLE controller. Choose the radio and
  enter its four-digit code. This works without a server.
- **Wi-Fi** uses the [server](../dewalt-sound-server/README.md) as the BLE
  central. The phone and Pi keep separate pairing credentials. Select
  the advertised server or enter its address, e.g. `raspberrypi.local:8080`.
  Verify the address before entering an API token. Local HTTP is plaintext.
  The token is stored in the device Keychain for that origin.

### Install on a Raspberry Pi Zero 2 W

1. In [Raspberry Pi Imager](https://www.raspberrypi.com/documentation/computers/imager.html)
   choose **Raspberry Pi OS Lite (64-bit)**, Bookworm or Trixie. Set the hostname
   to `dewalt`, configure your 2.4 GHz Wi-Fi and country, and create an account
   with a strong unique password. Enable SSH with password authentication.
2. Boot the Pi on a trusted network with internet access. Keep the iPhone on
   the same network and grant the app local network access. Allow a few
   minutes for first boot. The Pi needs Python 3, sudo and 512 MB free storage.
3. In **Wi-Fi → Install or Update Raspberry Pi Server**, enter the Imager username and tap
   **Find Raspberry Pi**. Use `dewalt.local` or the Pi's IPv4 address. Confirm
   the SSH fingerprint belongs to your Pi. The app remembers the fingerprint
   for future installs and asks separately if the key changes.
4. Enter the Imager password and tap **Trust and Install**. Keep the app open.
   The app transfers the bundled server over SSH, checks its SHA-256 digest,
   installs system packages, enables Bluetooth, Bonjour and the systemd
   service, and verifies the authenticated server response. The SSH password
   is used in memory only. The Pi generates the API token and sends it back
   over SSH. The app saves the token in Keychain and connects automatically.
5. Turn on the radio, choose it and enter the four-digit PIN shown on its display.

SSH uses port 22. The server uses HTTP on port 8080. Keep both on your
trusted LAN. Do not forward them to the internet. This flow does not
install Apple push credentials. Configure them separately for background
Live Activity updates.

Repeat the installation to update the server or recover the token after
reinstalling the app. Existing compatible settings and radio pairing data
are retained. If the startup check fails, the installer restores previous
server files. Installed OS packages remain. After a network interruption,
reconnect and retry. If the Pi cannot be found, try its IPv4 address from
your router. For custom ports, SSH keys only or a manually managed service,
use **Manual installation** and the [deployment guide](../dewalt-sound-server/README.md).

### Install a published server update

Go to **Settings → Connect via → Wi-Fi → Install or Update Raspberry Pi Server**. Tap
**Check for server updates** to fetch the latest stable release from
[vdkdamian/dewalt-sound-server](https://github.com/vdkdamian/dewalt-sound-server/releases).
Review the selected tag before confirming SSH installation. The app does not
compare versions or prevent a downgrade. Keep **Bundled with app** selected
to use the built-in version without a GitHub download.

The app accepts the ARM64 executable from that repository only. It checks the
asset size and GitHub-provided SHA-256 before upload. This trusts the repository
and GitHub release metadata. The installer and service definitions stay bundled
with the app. A failed download stops installation.

### Rebuild the bundled ARM64 server

The app already includes the compressed server. Developers changing the
server or kit can run `../dewalt-sound-server/deploy/build-pi-package.sh`
with Docker running and all three repositories checked out next to each
other. Rebuild the app afterwards. The script uses Swift 6.4.1 on ARM64
Debian Bookworm and statically links the Swift runtime. Keep the compressed
binary, digest and service definitions together. From `PiInstaller`, run
`swift test` and `python3 -B Checks/test_install.py` for offline checks.

### Switching connection

Use **Settings → Connect via** to change mode. Switching to Bluetooth asks
the server to release the radio. Switching back resumes the configured
server connection. Disconnecting the server's radio affects all clients.
The app polls the snapshot in the foreground. Wi-Fi controls the radio,
it does not stream the audio to the phone.

Without a connection to the radio, the app cannot know whether it is on. The power button is then gray and
the app shows the last known station with the time of the last information.

### Control the radio away from home

1. Update the Raspberry Pi server to a version with remote access (1.3.0 or later).
2. At home, open **Settings → Remote Access**, enter the relay address and tap **Pair This Device**.

The app then uses the home network when the server answers there and the relay otherwise. This also
applies to the buttons of the Live Activity. Commands are encrypted between the iPhone and the Pi.
The key is stored in the Keychain of this device only. Devices can be removed on the same screen
while at home. See the [server README](../dewalt-sound-server/README.md#remote-access) for the relay
and what it can see.

## Now playing

Tap the player above the tab bar for volume. FM and DAB supply station
identity. The kit checks [Nu op de Radio](https://nuopderadio.be/stubru/) for Studio Brussel
and other recognized VRT stations, and the station feeds for Qmusic Belgium and Joe Belgium over HTTPS on the phone and, during background pushes, on
the server. VRT track times use catalogue durations when available and a four-minute limit otherwise. Broadcast
delay and regional feeds can differ. Other sources show station, frequency
or input. No audio is uploaded.

Wi-Fi FM and DAB start a Live Activity when enabled in Settings. Tapping
it opens the player. It shows the volume, the radio's battery and, when the
station feed reports the length, the progress of the song. Tap a part of the
volume bar to set that volume, or a speaker to change it by one. The bar shows
a tap at once and returns to the previous volume if the radio does not answer.
The activity then also shows a clock.

### Controls and Lock Screen widgets

These need the Wi-Fi mode and also work without a Live Activity. Open the app once after installing or updating it.

- **Controls**: Radio On/Off, Next Favorite, Radio Louder and Radio Quieter. Add them to Control Center,
  the bottom corners of the Lock Screen or the Action button. Louder and Quieter change the volume by two.
- **Radio Volume 1, 2 and 3**: each sets its own volume, chosen under **Settings → Volume Buttons**. With
  **Restore Automatically** on for that button, the Raspberry Pi returns to the previous volume when the song ends, or after
  the chosen time (two minutes by default) when the song or its length is unknown. This needs server
  1.5.0 or later. Changing the volume in another way keeps that volume. The station feed can differ from what you hear.
- **Lock Screen widgets**: Now Playing as the line of text at the top or as the wide widget, and
  round widgets for the volume and the battery of the radio. A power symbol means that the radio is off, or
  that the server cannot find it. A crossed-out antenna means that the connection to the radio failed, and
  crossed-out Wi-Fi that the server cannot be reached.

iOS limits how often widgets update. They follow the app and the controls, and otherwise ask the server
about every fifteen minutes. A change made on the radio itself can therefore show later, also on the power
control. A song is replaced by the station when it ends.

The app and the extension share the server address and the remote access key through the app group
`group.` followed by your bundle identifier. With automatic signing, Xcode registers it on the first device build.

The buttons and controls also work while the iPhone is locked, so the API token is readable
after the first unlock since a restart. The iPhone must be able to reach the
server.

Enable Push Notifications on the app identifier for device signing. Without
the server's optional APNs setup, updates rely on foreground execution or a
button press and are marked stale after five minutes. Pushes from a server
older than 1.2.0 hide the volume and battery. See the
server README for the required credentials. Verify pushes on a physical
iPhone with the correct sandbox or production profile.
