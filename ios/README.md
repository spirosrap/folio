# Folio for iPhone

A small iPhone app around [Folio](https://github.com/spirosrap/folio), the self-hosted portfolio dashboard. It opens
your own Folio's page full screen, pairs itself with your Folio by scanning the QR code Folio shows, keeps the last
figures for when your computer can't be reached, and adds a Home Screen widget with your total and today's change.

## Pairing

On the computer Folio runs on, open **Settings › Phones and other devices › Pair a device**. In the app, tap **Scan
the QR code**, or type the address (`http://computer:8791`) and the six-digit code. The app keeps the secret Folio
gives it in the Keychain, shared only with its widget. If the phone is removed in Folio's Settings, the app comes back
to the pair screen.

The phone has to reach the computer: on the same network, or through Tailscale. Folio is plain HTTP, so the app allows
that (App Transport Security).

`folio://pair?base=<address>&c=<code>` fills the pair form.

## The widget

Small and medium sizes: the total, today's change in dollars and percent, and the time of the figures; the medium one
adds the three largest holdings. It asks Folio's `/api/glance` every 15 minutes and shows the last figures it has when
Folio can't be reached (their time in amber).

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
