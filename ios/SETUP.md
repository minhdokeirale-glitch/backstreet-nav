# Backstreet: iPhone app setup

About 10 minutes the first time. You need: your MacBook with Xcode, your iPhone 17 and its cable, and your Apple ID.

## 1. Create the project in Xcode

1. Open **Xcode → File → New → Project…**
2. Choose **iOS → App**, then **Next**.
3. Fill in:
   - Product Name: **Backstreet**
   - Team: your Apple ID. If it says "None", click **Add Account…** and sign in. A free Apple ID works.
   - Organization Identifier: anything unique, e.g. **com.minhdo**
   - Interface: **SwiftUI**, Language: **Swift**, Testing System / Storage: leave as **None**
4. Click **Next**, pick a folder (e.g. Documents), and click **Create**.

## 2. Add the app files

1. In the left sidebar (the Project navigator), open the yellow **Backstreet** folder.
2. Select **ContentView.swift**, press **Delete**, and choose **Move to Trash**.
3. Do the same for **BackstreetApp.swift** (Xcode made its own; you're replacing it).
4. From this download, drag these into the yellow **Backstreet** folder in Xcode:
   - `BackstreetApp.swift`
   - `WebView.swift`
   - `LocationService.swift`
   - the `web` folder
5. In the pop-up, tick **Copy items if needed** and make sure the **Backstreet** target is ticked. Click **Finish**.

## 3. Allow location and background guidance

1. Click the blue **Backstreet** project at the top of the sidebar, then the **Backstreet** target.
2. **Info** tab: hover over any row, click **+**, and add:
   - Key: **Privacy - Location When In Use Usage Description**
   - Value: **Backstreet uses your location to plan routes and guide you turn by turn.**
3. **Signing & Capabilities** tab: click **+ Capability**, add **Background Modes**, then tick:
   - **Location updates**
   - **Audio, AirPlay, and Picture in Picture**

## 4. Add the icon

1. In the sidebar, open **Assets** and click **AppIcon**.
2. Drag `AppIcon-1024.png` onto the empty **Any Appearance** square.

## 5. Install on your iPhone

1. Plug your iPhone into the Mac. Tap **Trust** on the phone if asked.
2. At the top of Xcode, click the device menu (next to "Backstreet") and choose your iPhone.
3. Press **Run** (the ▶ button, or Cmd+R).
4. First time only, on the iPhone:
   - If asked, turn on **Settings → Privacy & Security → Developer Mode** and restart the phone.
   - If the app won't open ("Untrusted Developer"), go to **Settings → General → VPN & Device Management**, tap your Apple ID, and tap **Trust**.
5. Open Backstreet and allow location **While Using the App**.

## Using it

- It loads the live site, so any updates I make reach the app automatically, without rebuilding. Without internet it falls back to the copy built into the app.
- Tap **Start** to navigate in the app: spoken turns keep coming with the screen locked or another app open. A blue location pill shows at the top of the screen while it's guiding you.
- Tap **Google Maps** to drive with CarPlay instead.
- If you go off the route while the screen is locked, it tells you to open Backstreet to reroute.

## Every 7 days (free Apple ID only)

Apps installed with a free Apple ID stop opening after 7 days. Plug the phone in and press **Run** in Xcode again; your saved street data and settings are kept. A paid Apple Developer account (A$149/year) makes it last a year.

## If something goes wrong

- **Red errors when you press Run:** take a screenshot of the error list (left sidebar, the ⚠ tab) and send it to me.
- **"Signing for Backstreet requires a development team":** set the Team in Signing & Capabilities to your Apple ID.
- **Location never asks / never works:** check the Info key in step 3 is spelled exactly as above.
