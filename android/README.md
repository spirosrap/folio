# Folio for Android

[Folio](https://github.com/spirosrap/folio) in an app of its own: the page from the computer Folio runs on, in a window without a browser around it, paired once with a code, a home-screen widget with your total and today's change, and Folio's notes as notifications.

Folio itself is unchanged and keeps running on your computer. The app needs Folio 18.1 or newer there, and 19.0 or newer for notifications.

## Pairing

On the computer Folio runs on, open **Settings › Phones and other devices › Pair a device**. In the app, choose **Scan the QR code** and point the phone at it, or type the address and the six-digit code it shows. The app keeps the secret Folio gives it (never backed up or carried to another phone), and opens Folio with it from then on.

If the phone is removed in Folio's Settings, or unpaired from the page's own Settings, the app goes back to pairing.

The phone has to reach the computer: on the same network, or with [Tailscale](https://tailscale.com) on. When it can't, the app shows the last figures it had and says so.

## Widget

Long-press the home screen, choose **Widgets**, then **Folio**. It shows the total, today's change, and the time of the figures; make it taller to see the three largest holdings with their day's change. It refreshes every 15 minutes (Android's shortest interval), and whenever the app is opened. A ⚠ beside the time means the last refresh could not reach Folio. On a day that isn't an ordinary trading day on an exchange behind your holdings (a holiday, the weekend, a short day), a line under the change says so and when each opens again, on the phone's clock: "Closed for New Year's Day · Xetra opens Mon 10:00 · New York 16:30" (Folio 19.1 and newer).

## Notifications

What Folio's inbox notes reaches the phone as a notification: with Folio 19.0, each paired device is set in Folio's Settings to **Off**, **Price alerts** (the alerts you set, the starting choice) or **Everything** (every note in the inbox: a sharp move, the day's close, the morning lesson). The phone's own choice is also in the page's Settings, when opened in the app. Price alerts have a channel of their own (**Price alerts**, with sound) and the rest arrive on **Noticed for you**, so either can be silenced in Android's settings. The app asks once whether it may show notifications. It looks every 15 minutes, with the widget, and whenever it is opened. Tapping a notification opens Folio at that note, and a note read in Folio's inbox, on any device, is taken back from the phone at the next look.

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
