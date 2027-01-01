# Folio for iPhone

A small iPhone app around [Folio](https://github.com/spirosrap/folio), the self-hosted portfolio dashboard. It opens
your own Folio's page full screen, pairs itself with your Folio by scanning the QR code Folio shows, keeps the last
figures for when your computer can't be reached, adds Home Screen and Lock Screen widgets with your total and today's change,
and shows Folio's notes as notifications.

## Pairing

On the computer Folio runs on, open **Settings › Phones and other devices › Pair a device**. In the app, tap **Scan
the QR code**, or type the address (`http://computer:8791`) and the six-digit code. The app keeps the secret Folio
gives it in the Keychain, shared only with its widget. If the phone is removed in Folio's Settings, the app comes back
to the pair screen.

The phone has to reach the computer: on the same network, or through Tailscale. Folio is plain HTTP, so the app allows
that (App Transport Security).

`folio://pair?base=<address>&c=<code>` fills the pair form.

## Notifications

With Folio 19.0 or newer, what Folio's inbox notes reaches the iPhone as a notification. Each paired device is set in
Folio's Settings to **Off**, **Price alerts** (the alerts you set, the starting choice) or **Everything** (every note in the
inbox); the phone's own choice is also in the page's Settings, opened in the app. The app asks once whether it may show
notifications. It looks whenever it is opened and when iOS gives it time in the background (Background App Refresh), which
iOS spaces out by how the phone is used, so a note can come late. Price alerts make a sound; other notes arrive quietly.
Tapping one opens Folio at that note, and a note read in Folio's inbox on any device is taken back at the next look.
There is no push service: Folio stays on your computer, and the phone asks it.

`Tests/notes/main.swift` checks which notes show and when, without Xcode:
`swiftc Shared/Notes.swift Tests/notes/main.swift -o /tmp/notes && /tmp/notes`.

## The widgets

Home Screen, small and medium: the total, today's change in dollars and percent, and the time of the figures; the medium one
adds the three largest holdings. Lock Screen: a line above the clock (the total and today's percent), a round one (today's
percent with its direction) and a rectangular one (the total and today's change). It asks Folio's `/api/glance` every 15 minutes and shows the last figures it has when
Folio can't be reached (their time in amber). On a day that isn't an ordinary trading day on an exchange behind your
holdings (a holiday, the weekend, a short day), the time gives way to a line saying so and when each opens again, on
the phone's clock ("Closed · Xetra opens Mon 10:00"), and the rectangular Lock Screen widget leads with it (Folio 19.1
and newer).

## Build

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Put your team and a bundle identifier of your own in
`Config/Local.xcconfig` (see `Config/Local.xcconfig.example`; the app group follows the bundle identifier), then:

```sh
xcodegen generate
xcodebuild -project Folio.xcodeproj -scheme Folio -configuration Release -destination 'generic/platform=iOS' -allowProvisioningUpdates build
```

## See also

[Folio](https://github.com/spirosrap/folio) itself, [Folio for Mac](https://github.com/spirosrap/folio-macos) and [Folio for Android](https://github.com/spirosrap/folio-android).

## Licence

MIT, as Folio.
