# Letterbox for iOS

Support chat inside your iOS app. People write to you from your app, and the chats land in your [Letterbox](https://www.useletterbox.com) inbox next to your email and live chat.

The chat is SwiftUI and looks at home on iOS: message bubbles with tails, sheets, haptics, Dynamic Type and dark mode. You can give it your app's colors, font and logo.

Full guide: [useletterbox.com/docs/guides/in-app-chat](https://www.useletterbox.com/docs/guides/in-app-chat)

## Install

iOS 16 or newer. In Xcode, choose **File > Add Package Dependencies** and add:

```
https://github.com/useLetterbox/letterbox-ios
```

## Show the chat

```swift
import Letterbox

// When your app starts. Nothing is sent until someone opens the chat.
Letterbox.configure(appKey: "YOUR_APP_KEY")

// Your Help button (UIKit or SwiftUI)
Letterbox.show()
```

Use any button you like, anywhere in your app: a row in Settings, a toolbar icon, a menu item, with your own text and look. Letterbox draws no button of its own. `show()` opens straight into the person's latest chat with its full history, or a new chat with your greeting if they haven't written before. Their earlier chats are a tap away at the top of the chat.

Your app key is in Settings > Live chat > Mobile app. To put the chat in your own screen instead of a sheet, use `LetterboxChatView` in SwiftUI.

## Your signed-in users

```swift
Letterbox.identify(id: user.id, hash: user.letterboxHash, name: user.name, email: user.email)
Letterbox.setAttributes(["plan": "Pro", "seats": 5])

// When they sign out
Letterbox.logout()

// When they delete their account: their chats are deleted too
try await Letterbox.deleteData()
```

Make `hash` on your server: an HMAC-SHA256 of the user's id with your identity secret.

## Your look

```swift
Letterbox.configure(appKey: "YOUR_APP_KEY", options: .init(theme: LetterboxTheme(
  accentColor: UIColor(named: "Brand"),
  fontName: "Inter-Regular",
  logo: UIImage(named: "Logo"),
  bubbles: .tails
)))
```

Anything you leave out follows Settings > Live chat > Mobile app. Change it any time with `Letterbox.theme = …`.

## Notifications

Upload your Apple push key in Settings > Live chat > Mobile app, turn on Push Notifications in Xcode, then:

```swift
func application(_ app: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
  Letterbox.setPushToken(token)
}

func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
  if Letterbox.handleNotification(response) { return }
}
```

The chat asks for notification permission only after someone has written, never at launch.

## Privacy

No tracking, no ads, no analytics, and no permissions asked at launch. The package includes Apple's privacy manifest. The guide lists what to declare in your App Store privacy details.

## License

Free to use in your own apps, paid or free, with your Letterbox account. It isn't open source: you can't use it with other services, share or resell it on its own, or build a competing product from it. See [LICENSE](LICENSE).
