# App Store preparation

Status (2026-12-24): app record created on team Cristoffer Crusell (W6GD3S4634).
- App ID `com.crusell.MCNotes` registered. App Store Connect app ID 6851659341, SKU `mcnotes-ios`.
- Store name: "MCNotes: Piano to Score" ("MCNotes" alone was taken). English (U.S.) primary.
- Version 1.0 page: promotional text, description, keywords, support and marketing URL, copyright, review notes saved (text from `Store/MCNotes/en-US/Listing.txt`).
- Availability: 174 countries and regions, China mainland excluded.
- App Information: subtitle "Sheet music from your playing" (sv: "Från pianospel till noter"), category Music, secondary Education.
- Age rating: 4+ (all questions answered No/None).
- Price: free (USD 0.00 base, all 174 countries and regions).
- Swedish localisation added; version text from `Store/MCNotes/sv-SE/Listing.txt`.
- App Privacy: "Data Not Collected" saved, not published. Revisit if the app ever adds analytics or a server.
- Not done: Paid Apps agreement (status New; legal entity must be updated first, account holder only), export purchase, privacy policy URL (page does not exist yet), content rights, screenshots, reviewer contact details, build.

## 1. Account (only the account holder can do these)

- [ ] Apple Developer Program membership (99 USD a year). The holder must be an adult; the seller name shown in the store is the holder's name (individual) or the company (organisation).
- [ ] App Store Connect > Business: accept the **Paid Apps agreement**, add bank account and tax forms. Required before any in-app purchase can be sold, and it can take days to clear.
- [ ] Invite the second person under Users and Access (role App Manager or Developer).

## 2. Identifiers

| Item | Proposed value | Note |
|---|---|---|
| Bundle ID | `com.crusell.MCNotes` | Already in `App/project.yml`. Cannot change after the first upload. |
| App name | MCNotes | Must be free in the store; fallback "MCNotes: Piano to Score". |
| SKU | `mcnotes-ios` | Internal only. |
| Primary language | English (U.S.) | Swedish as a second localisation later. |
| Export unlock product ID | `com.crusell.MCNotes.export` | Non-consumable, Family Sharing on. |
| Price of unlock | Nearest price point to 50 SEK | App itself: free. |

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
  > - Free to record, transcribe, edit and play
  > - One small one-time purchase unlocks export: PDF, MusicXML, MIDI and audio. No subscription.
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
- **In-app purchase review**: needs a screenshot of the purchase screen and a note: "Unlocks export of the score as PDF, MusicXML, MIDI and audio."
- **Review notes**: "No login. To test: tap Record, allow the microphone, play any piano audio near the device for ten seconds, tap Stop. Transcription runs on the device."

## 5. What the app still needs before a first upload

- [ ] Signing team set in `App/project.yml` (`DEVELOPMENT_TEAM`).
- [ ] App icon, 1024 pt. None exists yet.
- [ ] Export unlock with StoreKit 2: product above, purchase and restore, export gated behind it. Not built yet.
- [ ] `ITSAppUsesNonExemptEncryption` key and a privacy manifest (`PrivacyInfo.xcprivacy`) for file timestamp and UserDefaults use.
- [ ] Privacy policy page on the website.
- [ ] Screenshots from the real app: iPhone 6.9 inch and iPad 13 inch, at least three each.
- [ ] Version 1.0, build number scheme.

## 6. Order

1. Membership and Paid Apps agreement (slowest, start first).
2. Create the app record and the in-app purchase in App Store Connect.
3. Finish the items in section 5.
4. Upload a build, test with TestFlight (internal testers need no review).
5. Fill in listing and questionnaires, submit app and in-app purchase together.

## Website pages (deployed 2026-12-24)

`Site/mcnotes/privacy/index.html` and `Site/mcnotes/support/index.html`. Contact email: mcnotes@crusell.net.

The pages promise things the app must keep true:
- Restore Purchases is on the export screen.
- No analytics, advertising, tracking, accounts or third-party SDKs that collect data.
- A piece can be deleted in the library; recordings and scores live in the app's Documents folder (included in device backups).

Set in App Store Connect, both languages: Privacy Policy URL https://martincrusell.com/mcnotes/privacy/ and Support URL https://martincrusell.com/mcnotes/support/.

## Screenshots (uploaded 2026-12-24)

Uploaded per language (en-US, sv): 5 iPhone in the required 6.3" slot and 3 iPad in the 13" slot.
- iPhone files are 1206×2622 copies in `Store/MCNotes/<locale>/iPhone-6.3/`, resized from the 1320×2868 originals (the required slot rejects 1320×2868; Apple scales the 6.3" set to other iPhone sizes).
- These are marketing composites. Replace with real captures from the release build before submitting (guideline 2.3.3); Swedish captions currently surround English UI.
- App icon is not uploaded here: App Store Connect takes it from the build (`AppIcon` in the asset catalog).
