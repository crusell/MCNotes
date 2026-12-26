# App Store preparation

Status (2026-12-24): app record created on team Cristoffer Crusell (W6GD3S4634).
- App ID `com.crusell.MCNotes` registered. App Store Connect app ID 6851659341, SKU `mcnotes-ios`.
- Store name: "MCNotes: Piano to Score" ("MCNotes" alone was taken). English (U.S.) primary.
- Version 1.0 page: promotional text, description, keywords, support and marketing URL, copyright, review notes saved (text from `Store/MCNotes/en-US/Listing.txt`).
- Availability: 174 countries and regions, China mainland excluded.
- App Information: subtitle "Sheet music from your playing" (sv: "Från pianospel till noter"), category Music, secondary Education.
- Age rating: 4+ (all questions answered No/None).
- Price: free (USD 0.00 base, all 174 countries and regions). **Export is free too, for now (decided 2026-12-25): no in-app purchase, so the Paid Apps agreement is not needed.**
- Swedish localisation added; version text from `Store/MCNotes/sv-SE/Listing.txt`.
- App Privacy: "Data Not Collected" saved, not published. Revisit if the app ever adds analytics or a server.
- Not done: content rights, reviewer contact details, build.

## 1. Account (only the account holder can do these)

- [ ] Apple Developer Program membership (99 USD a year). The holder must be an adult; the seller name shown in the store is the holder's name (individual) or the company (organisation).
- Paid Apps agreement, bank account and tax forms: only if the app or an export unlock is sold later. It can take days to clear.
- [ ] Invite the second person under Users and Access (role App Manager or Developer).

## 2. Identifiers

| Item | Proposed value | Note |
|---|---|---|
| Bundle ID | `com.crusell.MCNotes` | Already in `App/project.yml`. Cannot change after the first upload. |
| App name | MCNotes | Must be free in the store; fallback "MCNotes: Piano to Score". |
| SKU | `mcnotes-ios` | Internal only. |
| Primary language | English (U.S.) | Swedish as a second localisation later. |

## 3. Store listing (drafts)

- **Subtitle** (30 max): `Play piano. Get the score.`
- **Promotional text** (170 max): `Put your phone on the piano and play. MCNotes writes down what it hears as sheet music you can edit, play back and share.`
- **Keywords** (100 max): `piano,sheet music,transcribe,notation,score,notes,musicxml,midi,record,composer,practice,pdf`
- **Category**: Music. Secondary: Education.
- **Description**:

  > MCNotes listens to you play the piano and writes it down as sheet music.
  >
  > Record a piece. A few seconds later you have a score with both hands, key and bars. Fix a wrong note by dragging it. Play it back with a grand piano. Compare what you played with what was written.
  >
  > - Works on iPhone and iPad
  > - Everything happens on your device. No account, no upload, nothing collected.
  > - Free: record, transcribe, edit, play and export (PDF, MusicXML, MIDI and audio). No purchases, no subscription.
  > - Open source (GPLv3)
  >
  > Made by Martin Crusell and Cristoffer Crusell.

- **Support URL**: https://martincrusell.com/mcnotes/
- **Marketing URL**: https://martincrusell.com/mcnotes/
- **Privacy policy URL**: https://martincrusell.com/mcnotes/privacy/ (page to be written)
- **Copyright**: `2026 Martin Crusell and Cristoffer Crusell`

## 4. Questionnaires

- **App Privacy**: "Data Not Collected". True today: no network code, no analytics, recordings stay in the app's folder.
- **Age rating**: 4+ (no to every content question).
- **Export compliance**: no encryption beyond Apple's own. Set `ITSAppUsesNonExemptEncryption = NO` in the app's Info.plist so the question is not asked on each upload.
- **Content rights**: third-party content is used with licences: Bravura font (SIL OFL), Salamander piano samples (CC BY 3.0), Basic Pitch model (Apache 2.0). Credits are in the app's Help screen.
- **Review notes**: "No login. To test: tap Record, allow the microphone, play any piano audio near the device for ten seconds, tap Stop. Transcription runs on the device."

## 5. What the app has for a first upload

- [x] App icon, `ITSAppUsesNonExemptEncryption = NO`, privacy policy page, version 1.0 (`MARKETING_VERSION` in `App/project.yml`), build number 1.
- [x] Privacy manifest `App/MCNotes/Resources/PrivacyInfo.xcprivacy`: no tracking, no collected data; reasons for UserDefaults (CA92.1), file timestamps (C617.1) and system boot time (35F9.1). Add a reason when the app starts using another required-reason API.
- [x] Screenshots from the real app (see Screenshots below).

## 6. Upload and review

The signing team is passed on the command line, not stored in the project.

```sh
cd App
xcodebuild -project MCNotes.xcodeproj -scheme MCNotes -configuration Release \
  -destination "generic/platform=iOS" -archivePath <dir>/MCNotes.xcarchive \
  DEVELOPMENT_TEAM=<team id> -allowProvisioningUpdates archive
xcodebuild -exportArchive -archivePath <dir>/MCNotes.xcarchive \
  -exportOptionsPlist ExportOptions.plist -exportPath <dir>/export -allowProvisioningUpdates
```

`ExportOptions.plist`: `method` `app-store-connect`, `destination` `upload`, `teamID`, `signingStyle` `automatic`. The upload needs an Apple Account with App Store Connect access signed in under Xcode > Settings > Accounts; without it the export stops with "Failed to Use Accounts". Raise `CURRENT_PROJECT_VERSION` for each new upload of the same version.

In App Store Connect, on the version page: select the build, set **Version Release** to "Manually release this version" (the app waits as Pending Developer Release after approval), fill in the review contact, then add for review.

## Website pages (deployed 2026-12-24)

`Site/mcnotes/privacy/index.html` and `Site/mcnotes/support/index.html`. Contact email: mcnotes@crusell.net.

The pages promise things the app must keep true:
- The app is free and has no purchases.
- No analytics, advertising, tracking, accounts or third-party SDKs that collect data.
- A piece can be deleted in the library; recordings and scores live in the app's Documents folder (included in device backups).

Set in App Store Connect, both languages: Privacy Policy URL https://martincrusell.com/mcnotes/privacy/ and Support URL https://martincrusell.com/mcnotes/support/.

## Screenshots (real captures, 2026-12-26)

Captured in the simulator with `xcrun simctl io <device> screenshot`, status bar set with `simctl status_bar override --time 9:41`, Swedish with launch arguments `-AppleLanguages "(sv)" -AppleLocale sv_SE`. No captions or frames.
- iPhone: 5 per language, 1206×2622 (iPhone 18 Pro), in `Store/MCNotes/<locale>/iPhone-6.3/`. Apple scales this set to other iPhone sizes.
- iPad: 3 per language, 2064×2752 portrait (iPad Pro 13-inch), in `Store/MCNotes/<locale>/iPad/`.
- Screens: score, recording, compare, editor, export. The editor is shown without a selected note.
- App icon is not uploaded here: App Store Connect takes it from the build (`AppIcon` in the asset catalog).
