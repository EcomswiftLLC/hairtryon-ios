# Lustra: AdMob ids

Created 2026-11-25 in the Ecom Swift AdMob account (publisher `pub-8621573128492952`), through the owner's logged-in Chrome. No payment or tax data was entered.

| Item | Name in AdMob | Id |
|---|---|---|
| iOS app (not yet in the App Store, answered "No" to published) | Hair Color Changer: Lustra | `ca-app-pub-8621573128492952~5003586562` |
| Banner ad unit | Lustra Home Banner | `ca-app-pub-8621573128492952/9761089220` |

AdMob console: https://admob.google.com/v2/apps/5003586562/overview

- `Config/Release.xcconfig` holds these two ids (`ADMOB_APP_ID`, `ADMOB_BANNER_UNIT_ID`). `Config/Debug.xcconfig` keeps Google's public test ids. The release workflow refuses test ids in a release.
- Status in AdMob: "Requires review" until the App Store listing is linked. New units may take up to an hour to serve ads. After the app is live: AdMob > Apps > Hair Color Changer: Lustra > Add store listing.
- `app-ads.txt` already lists this publisher id at https://ecomswiftllc.github.io/app-ads.txt (shared by every app of the account). Set the developer website of the App Store listing so Apple and AdMob can match it.
- Recommended in AdMob: maximum ad content rating General or Parental Guidance and block sensitive categories, to match the 4+ age rating.
- Policy reminders (HARD): the only ad is the banner on the Home screen, never over editing controls and never during onboarding. Saving, sharing and exporting are never gated by an ad. CI fails a Release build that contains any other ad unit id.
