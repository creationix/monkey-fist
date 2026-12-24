# Google Play: listing and forms

What the Play Console asks for, ready to paste. The graphics beside this file
come from `tools/play-graphics.swift`; the App Bundle comes from CI (each
version's GitHub release has `monkey-fist-X.Y.Z.aab`).

## App details

- **App name** (30 characters at most): Monkey Fist
- **App or game:** Game. **Free or paid:** Paid, $0.99, with no in-app purchases
  (Tim's decision, 2 Dec 2026). Paid can't become free-then-paid again, so this
  is fixed. Selling needs the account's payments profile (bank and tax), and
  makes the account a trader under the EU's Digital Services Act: its address,
  phone and email show on EU listings.
- **Category:** Puzzle. **Tags:** Puzzle, Logic, Casual.
- **Website:** https://monkey-fist.creationix.com/
- **Email** (shown on the listing): tim@creationix.com
- **Privacy policy:** https://monkey-fist.creationix.com/privacy.md

## Short description (80 characters at most)

Tap the ropes in the right order to untangle the knot. 120 levels, no ads.

## Full description

Monkey Fist is a calm, clever puzzle about untangling rope.

Every level is a tangle of braided ropes on a square or hexagonal grid. Tap a
rope and it slides out along its path, unless another rope is in the way. Find
the right order, and clear the board in as few taps as you can.

- 120 Journey levels in 12 chapters, from three ropes to boards of more than forty.
- Mirrors that turn a sliding rope, and springs that send it back.
- Earn up to three stars on each level by matching its par.
- Custom sets: choose the grid, the size and the difficulty, and play a new set
  of levels made just for those settings. Share a set with a link.
- Undo, hints and an auto-solve when you're stuck.
- Gentle music and sound, high-contrast mode and adjustable speed.
- No ads, no in-app purchases, no accounts. Nothing about your play is shared
  unless you say yes. Works offline.

Every level is generated on your device from its own seed, so the Journey is the
same for everyone, and Custom sets have no end.

## Graphics

- **App icon:** `icon-512.png` (512 x 512).
- **Feature graphic:** `feature-graphic.png` (1024 x 500).
- **Phone screenshots:** `phone-1.png` to `phone-5.png`: the levels screen,
  levels 15 (square), 50 (hex) and 120, and a result: from
  `flutter/integration_test/play_test.dart` on a Pixel 8 Pro.
- **TV banner:** `tv-banner.png` (1280 x 720).
- **Android TV screenshots:** `tv-1.png` to `tv-5.png` (1920 x 1080): the same
  five screens as a TV shows them, with the remote's highlight, from
  `flutter/tool/tv_screenshots.dart`. Uploading several at once puts them out of
  order: attach them one at a time from the asset library.

## Android TV

The one app bundle serves phones and TVs, but Google reviews the TV side
separately. In Test and release → Advanced settings → Form factors: add Android
TV, upload the TV graphics above to the store listing, then opt in and agree to
the review policy. Stay on the mobile release track: a TV track of its own is
optional, and choosing one can't be undone.

## App content (Policy → App content)

- **Privacy policy:** the URL above.
- **Ads:** No, the app doesn't contain ads.
- **App access:** All functionality is available without special access.
- **Content rating** (the IARC questionnaire): category Game; then No to every
  question (violence, fear, sexuality, language, controlled substances, crude
  humor, gambling or simulated gambling, users interacting or sharing content,
  sharing location, digital purchases). Expect Everyone / PEGI 3.
- **Target audience:** every age group, children under 13 included (Tim's
  decision, 2 Dec 2026): the game is for everyone. That brings Google's Families
  policy. The app has no ads, no third-party services, and no links out of the
  app except the set link a player copies. It's no longer true that it collects
  no data (see Data safety, next), so the Families answers given on that basis
  need checking again; joining "Teacher Approved" is optional.
- **Data safety:** the app collects data, all of it optional, sent over HTTPS, for
  analytics, and shared with nobody. No accounts; no way to ask for deletion, as
  nothing says whose it is.
  - **App activity, Other actions:** finished Journey levels, after a yes, and the
    feedback answers and ratings a player picks. Nothing they typed is sent.
- **Government apps, financial features, health, news:** No to each.

## Closed testing (the 14-day test before production)

A new personal developer account must run a closed test with at least 12
testers opted in for 14 days in a row before it can publish to production.

1. **Testing → Closed testing → Create track** (or use "Alpha").
2. **Testers:** a list of email addresses, or a Google Group (easiest: testers
   join the group themselves). Each tester's Google account must be the one on
   their phone.
3. **Create release:** upload `monkey-fist-X.Y.Z.aab` from the latest GitHub
   release. Play App Signing: accept Google's managed signing key; the key CI
   signs with becomes the upload key.
4. Send testers the **opt-in link** from the track's Testers tab. They accept,
   then install Monkey Fist from the Play Store.

   Closed testers must buy a paid app ("Testers must purchase paid apps when
   participating in open or closed tests", Play Console Help 9845334), so each
   tester also gets a **promo code**: Monetize with Play → Promo codes, a
   paid-app promotion, up to 500 one-time codes a quarter (Help 6321495). Help
   doesn't say whether codes redeem before the app is in production: have one
   tester try one first. If they don't, testers buy it and are refunded in
   Order management, without revoking, so they keep the app. Internal testers
   install paid apps free, but don't count toward the 12.
5. Before promoting a build to production, take its number off
   [`testing.json`](../../../testing.json) and push: until then every copy of
   that build asks its player to share, as a tester's does.
6. The 14 days count while at least 12 testers stay opted in. New builds can be
   uploaded to the same track at any time; testers get them as normal updates.

A copy installed from a GitHub APK can't be updated from Play: Play signs with
its own key. Testers who sideloaded need to uninstall that copy first.
