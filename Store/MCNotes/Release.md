# MCNotes release handoff

The artwork and copy describe the planned product at https://martincrusell.com/mcnotes/. The public README at https://github.com/crusell/MCNotes describes an early prototype. Check every claim against the signed build. Nothing has been submitted.

## Artwork

Import AppIcon.appiconset into Assets.xcassets and select AppIcon in the iOS target. Resolve any existing set with the same name first. The three opaque 1024 px files have square corners for system masking. MCNotes.svg is the editable master for the default design. Test all appearances on the Home Screen, in Settings and in search.

Use the numbered files in order. Each locale has five 1320 × 2868 iPhone images and three 2752 × 2064 iPad images. These are marketing composites using the website's device illustrations, enlarged on iPhone. Replace with matching release captures before submission. Swedish captions currently surround English UI. Capture Swedish UI if supported. Verify rights to the displayed sample score and all bundled content.

## App Store Connect

- Suggested primary category Music. Use the existing bundle ID, developer team, version and SKU. Confirm name availability, copyright owner and release year. Marketing URL https://martincrusell.com/mcnotes/
- Publish support and privacy pages using the accompanying drafts after verification. Enter the live URLs, link the policy in the app and add private reviewer contact details.
- Check recording storage, deletion, backups, logs, purchases, analytics and every SDK before answering App Privacy. On-device transcription alone does not establish that no data is collected. Complete the age rating, content rights, export compliance, accessibility and territory questions from the actual build.
- Confirm the free tier. Configure export as a non-consumable with the identifier used in code. The site suggests approximately SEK 50. Confirm the price and territories. Test purchase, cancellation and restore. Attach a real screenshot of the purchase screen for review and submit the first purchase with the app.
- Archive and validate in Xcode. Test on iPhone and iPad through TestFlight, including microphone denial, offline transcription, playback and all four exports. Update screenshots and copy for any differences.

## Proposed reviewer notes

Allow microphone access and record a few bars of solo piano. Stop recording and wait for the score. Play it back, compare it with the original recording and edit a note. Open Share to test the one-time export unlock and export a PDF. Transcription runs on the device.

Before sending, add the exact restore path, any sign-in details and a way to test without a piano if available.

## Apple references

https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications
https://developer.apple.com/help/app-review/guideline-reference/2-3-3-screenshots/
https://developer.apple.com/app-store/app-privacy-details/
