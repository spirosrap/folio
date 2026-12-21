# Folio for Android

[Folio](https://github.com/spirosrap/folio) in an app of its own: the page from the computer Folio runs on, in a window without a browser around it, paired once with a code, and a home-screen widget with your total and today's change.

Folio itself is unchanged and keeps running on your computer. The app needs Folio 18.1 or newer there.

## Pairing

On the computer Folio runs on, open **Settings › Phones and other devices › Pair a device**. In the app, choose **Scan the QR code** and point the phone at it, or type the address and the six-digit code it shows. The app keeps the secret Folio gives it (never backed up or carried to another phone), and opens Folio with it from then on.

If the phone is removed in Folio's Settings, or unpaired from the page's own Settings, the app goes back to pairing.

The phone has to reach the computer: on the same network, or with [Tailscale](https://tailscale.com) on. When it can't, the app shows the last figures it had and says so.

## Widget

Long-press the home screen, choose **Widgets**, then **Folio**. It shows the total, today's change, and the time of the figures; make it taller to see the three largest holdings with their day's change. It refreshes every 15 minutes (Android's shortest interval), and whenever the app is opened. A ⚠ beside the time means the last refresh could not reach Folio.

## Build

Needs the Android SDK (`ANDROID_HOME`, default `~/Android/Sdk`) and JDK 17.

```sh
scripts/build.sh               # privacy check, unit tests, lint, signed release build, adb install
scripts/build.sh --no-install
```

The release key is kept outside the repository, in `$FOLIO_ANDROID_HOME` (default `~/.local/share/folio-android`): `folio-release.jks` and a file `password`. Without them the release build is unsigned. A debug build (`./gradlew assembleDebug`) installs beside the release one as `com.spiros.folio.debug`.

`folio://pair?base=<address>&c=<code>` opens the pairing form filled in (you still tap Pair).

## See also

[Folio](https://github.com/spirosrap/folio) itself, [Folio for Mac](https://github.com/spirosrap/folio-macos) and [Folio for iPhone](https://github.com/spirosrap/folio-ios).

## Licence

MIT, as Folio.
