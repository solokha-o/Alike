# Alike Pro subscriptions

This document is the release and QA reference for Alike Pro subscriptions. The
production identifiers are defined in `SubscriptionCatalog.production`; the
local StoreKit mirror is `Alike/Configuration/Alike.storekit`.

## Product catalog

All products belong to the single **Alike Pro** auto-renewable subscription
group.

| Presentation | Plan | Product ID | Duration | Intended US price | Introductory offer | Service level |
| --- | --- | --- | --- | ---: | --- | ---: |
| Primary | Yearly | `com.alike.app.pro.yearly` | 1 year | $34.99 | 7-day free trial | 1 |
| Secondary | Monthly | `com.alike.app.pro.monthly` | 1 month | $8.99 | None | 2 |

The table shows the intended price, not the live one. On 13.11.2026 App Store
Connect sold the United States at monthly $5.99 and yearly $34.99; Germany at
€6.99 and €39.99; Ukraine at $6.99 and $39.99. Check the live price in App Store
Connect before a price decision.

Paywall Experiment A raises only the monthly price. It started on 14.11.2026
(scheduled on 13.11.2026 through the API; the plan first said the release date
of the ASO R2 texts). App Store Connect calculates every territory from a United States
base of $9.99 (Germany becomes €9.99), then the United States row is set to
$8.99 by hand. The option "Preserve current price for existing subscribers"
keeps the old price for current monthly subscribers. The yearly price does not
change. The app never states a price: the paywall shows StoreKit `displayPrice`.

Product IDs are permanent. App Store Connect, application code, this document,
and the StoreKit configuration must match exactly. Never rename or reuse an ID
for a different product.

### Lifetime (non-consumable)

| Product ID | Type | Intended US price | Status |
| --- | --- | ---: | --- |
| `com.alike.app.pro.lifetime` | Non-consumable | $49.99 (decided for Experiment B; the StoreKit file matches) | Not in App Store Connect; the paywall offers it only when `PaywallFeatureFlags.showsLifetimeOption` is on (Debug: `-ShowLifetimeOption`) |

`SubscriptionCatalog.production` knows this ID as `lifetimeProductID`. It is
not a `SubscriptionPlan`: it has no duration, no trial and no subscription
group. Owning it grants Premium with no expiration date, and it outranks any
active subscription. A refund (revocation) removes Premium on the next
entitlement refresh. `SubscriptionStore.loadProducts` asks StoreKit for it with
the plans but does not need it: until App Store Connect sells it, StoreKit
omits it, `lifetimeProduct` stays `nil` and the plans load as before.
`purchaseLifetime()` sells it once it has loaded. The price, Family Sharing and
the paywall option belong to Experiment B. Its 18 StoreKit localizations are a
draft for that card to review before the product is created in App Store
Connect: `upload-localizations` pushes them once the product exists there.

### A product ID never leaves the catalog

`SubscriptionStore` grants Premium only for IDs in `SubscriptionCatalog`. Once a
product has been sold, its ID stays in the catalog for good — after an
experiment ends, after a price moves to a new product, always. Removing it
takes Premium away from everyone who bought it.

- A plan's sold product is `productID(for:)`. To sell a plan under a new ID,
  move the old one to `additionalProductIDs` for that plan: its owners keep
  Premium, and the paywall stops offering it.
- The lifetime ID stays in `lifetimeProductID`.
- A changed price on an existing product needs no catalog change.

Customer-facing paywalls must use StoreKit's localized `displayName` and
`displayPrice`. The prices above describe the intended App Store Connect setup;
they are not a currency-formatting source for UI.

## Localizations

Localized product copy lives in `Alike/Configuration/Alike.storekit` and is the
source `tools/prepare_app_store_upload_bundle.py` reads to emit
`build/generated/store_upload/iap_metadata/app_store_connect_iap_metadata.json`.
App Store Connect limits the display name to 30 characters and the description
to 45.

Locales below are the App Store Connect codes the generated JSON carries; the
StoreKit file spells the same ones `en_US`, `uk`, `de_DE`, `fr_FR`, `es_ES`,
`es_MX`, `pt_BR`, `it_IT`, `nl_NL`, `pl_PL`, `tr_TR`, `zh_TW` and `ar_SA`. The
two codes that are not a plain underscore swap are `zh_TW`, which App Store
Connect calls `zh-Hant`, and `it_IT`/`pl_PL`/`tr_TR`, which it calls bare `it`,
`pl` and `tr`; `STOREKIT_TO_APP_STORE_LOCALE` in
`tools/prepare_app_store_upload_bundle.py` holds the mapping, and
`validate_storekit_locale_coverage` fails generation when the StoreKit file is
missing a locale the listing ships.

| Product | Locale | Display name | Description |
| --- | --- | --- | --- |
| Group | en-US | Alike Pro | — |
| Group | uk | Alike Pro | — |
| Group | de-DE | Alike Pro | — |
| Group | fr-FR | Alike Pro | — |
| Group | es-ES | Alike Pro | — |
| Group | es-MX | Alike Pro | — |
| Group | pt-BR | Alike Pro | — |
| Group | it | Alike Pro | — |
| Group | nl-NL | Alike Pro | — |
| Group | pl | Alike Pro | — |
| Group | tr | Alike Pro | — |
| Group | zh-Hant | Alike Pro | — |
| Group | ar-SA | Alike Pro | — |
| Group | en-GB | Alike Pro | — |
| Group | en-CA | Alike Pro | — |
| Group | en-AU | Alike Pro | — |
| Group | fr-CA | Alike Pro | — |
| Yearly | en-US | Alike Pro Yearly | Unlock every Pro tool, billed once a year. |
| Yearly | uk | Alike Pro на рік | Усі функції Alike Pro, оплата раз на рік. |
| Yearly | de-DE | Alike Pro Jahresplan | Alle Pro-Funktionen, einmal jährlich. |
| Yearly | fr-FR | Alike Pro annuel | Tous les outils Pro, une fois par an. |
| Yearly | es-ES | Alike Pro anual | Todas las funciones Pro, pago anual. |
| Yearly | es-MX | Alike Pro anual | Todas las funciones Pro, pago anual. |
| Yearly | pt-BR | Alike Pro anual | Todos os recursos Pro, pagamento anual. |
| Yearly | it | Alike Pro annuale | Tutti gli strumenti Pro, pagamento annuale. |
| Yearly | nl-NL | Alike Pro jaarlijks | Alle Pro-functies, jaarlijks betaald. |
| Yearly | pl | Alike Pro rocznie | Wszystkie funkcje Pro, płatność roczna. |
| Yearly | tr | Alike Pro yıllık | Tüm Pro araçları, yıllık ödeme. |
| Yearly | zh-Hant | Alike Pro 年繳 | 解鎖所有 Pro 功能，年繳一次。 |
| Yearly | ar-SA | ‏Alike Pro سنويًا | كل أدوات Pro بفاتورة سنوية واحدة. |
| Yearly | en-GB | Alike Pro Yearly | Unlock every Pro tool, billed once a year. |
| Yearly | en-CA | Alike Pro Yearly | Unlock every Pro tool, billed once a year. |
| Yearly | en-AU | Alike Pro Yearly | Unlock every Pro tool, billed once a year. |
| Yearly | fr-CA | Alike Pro annuel | Tous les outils Pro, une fois par an. |
| Monthly | en-US | Alike Pro Monthly | Unlock all Alike Pro photo cleanup features. |
| Monthly | uk | Alike Pro на місяць | Усі функції очищення фото Alike Pro. |
| Monthly | de-DE | Alike Pro Monatsplan | Alle Aufräumfunktionen von Alike Pro. |
| Monthly | fr-FR | Alike Pro mensuel | Tout le nettoyage photo d’Alike Pro. |
| Monthly | es-ES | Alike Pro mensual | Toda la limpieza de fotos de Alike Pro. |
| Monthly | es-MX | Alike Pro mensual | Toda la limpieza de fotos de Alike Pro. |
| Monthly | pt-BR | Alike Pro mensal | Toda a limpeza de fotos do Alike Pro. |
| Monthly | it | Alike Pro mensile | Tutta la pulizia foto di Alike Pro. |
| Monthly | nl-NL | Alike Pro maandelijks | Al het opruimwerk van Alike Pro. |
| Monthly | pl | Alike Pro miesięcznie | Wszystkie porządki w zdjęciach Alike Pro. |
| Monthly | tr | Alike Pro aylık | Alike Pro'nun tüm fotoğraf temizliği. |
| Monthly | zh-Hant | Alike Pro 月繳 | Alike Pro 的完整照片清理功能。 |
| Monthly | ar-SA | ‏Alike Pro شهريًا | تنظيف صور Alike Pro بالكامل، شهريًا. |
| Monthly | en-GB | Alike Pro Monthly | Unlock all Alike Pro photo cleanup features. |
| Monthly | en-CA | Alike Pro Monthly | Unlock all Alike Pro photo cleanup features. |
| Monthly | en-AU | Alike Pro Monthly | Unlock all Alike Pro photo cleanup features. |
| Monthly | fr-CA | Alike Pro mensuel | Tout le nettoyage photo d’Alike Pro. |

The paywall shows StoreKit's localized `displayName`, so a missing locale means
that storefront falls back to English plan names in the paywall and in
Settings, then Subscriptions.

`fastlane deliver` does not touch in-app purchases. Subscription and group
localizations reach App Store Connect only through
`bundle exec ruby tools/app_store_iap_metadata.rb upload-localizations`, which
is not wired into any lane. That script upserts localizations onto products
that already exist; it never creates the group or the products. It also
tolerates HTTP 400/409/422 for any locale other than `en-US` by counting it as
skipped rather than failing, so a run that skipped every localization still
exits successfully. Read the `skipped` line in its output before assuming the
sixteen locales other than `en-US` — `uk`, `de-DE`, `fr-FR`, `es-ES`, `es-MX`,
`pt-BR`, `it`, `nl-NL`, `pl`, `tr`, `zh-Hant`, `ar-SA`, `en-GB`, `en-CA`,
`en-AU`, `fr-CA` — landed, then confirm with
`status`: it prints `localizations=16/17 missing=fr-CA` rather than a bare
count, with the
expectation taken from the payload, so a locale added to the StoreKit file
moves the check with it. Re-run or add by hand anything it names.

The same script has `status` (read-only, safe to run first),
`upload-introductory-offers` and `upload-review-screenshots`. The screenshot
comes from `--screenshot PATH`, or from `ALIKE_IAP_REVIEW_SCREENSHOT_PATH` in
`.env` when the flag is omitted:

```sh
bundle exec ruby tools/app_store_iap_metadata.rb status
bundle exec ruby tools/app_store_iap_metadata.rb upload-introductory-offers
bundle exec ruby tools/app_store_iap_metadata.rb upload-review-screenshots \
  --screenshot Docs/images/review/11-paywall-disclosure.png
```

## Introductory offer

The yearly free trial is configured in `Alike.storekit` as an
`introductoryOffer` and exported to the generated metadata as
`FREE_TRIAL` / `ONE_WEEK` / `numberOfPeriods 1`. App Store Connect has no
"7 days" duration — `ONE_WEEK` is the value that matches `P1W` in StoreKit and
the "7-day free trial" wording on the paywall. Changing one without the other
makes the paywall disclosure false, which is a review rejection.

App Store Connect requires every introductory offer to name a **territory**;
there is no "all storefronts" form. `upload-introductory-offers` therefore
creates one offer per territory, using the subscription's own price
territories as the scope (175 for Alike Pro Yearly). Re-running it is safe:
territories that already carry a matching offer are reported as unchanged. If a
territory has an offer that does *not* match the local configuration, the
command fails and names those territories rather than stacking a second offer
or deleting the existing one — resolve those in App Store Connect by hand.

Eligibility is not a field. An introductory offer is only ever granted to a
customer who has never subscribed in the group, which is why the paywall says
"for eligible new subscribers".

For the same reason the static product descriptions above name no trial at all.
They are the same string for everyone, so an ineligible returning subscriber
reads them too, and the hedge does not fit: App Store Connect caps a product
description at 45 characters and "Unlock every Pro tool. First 7 days free."
already spends 41. The trial is promised only where eligibility is known — the
paywall, hedged per `Docs/legal/subscription-disclosure.md`.
`validate_iap_product_localizations` fails generation if a trial claim
reappears in any of the seventeen locales, Arabic included:
`IAP_TRIAL_CLAIM_TOKENS` carries the مجان and تجرب stems.

## Price changes and win-back offers

`tools/app_store_iap_metadata.rb` has 3 commands that change prices and
offers through the App Store Connect API:

- `schedule-subscription-price` schedules a new price for one subscription.
- `cancel-subscription-price` deletes a scheduled price before its start date.
- `upload-win-back-offer` creates one win-back offer for one subscription.

All 3 follow the same rules:

- Without `--apply` the command only reads and prints the plan. It writes
  nothing.
- Use `--apply` against the real App Store Connect only after the owner says
  "yes" in chat for that change.
- A re-run is safe. What already matches shows as `unchanged`.
- A conflict shows by territory or by offer id. With any conflict, `--apply`
  writes nothing. Resolve the conflict in App Store Connect by hand.
- Territories are App Store Connect alpha-3 codes: `USA`, `DEU`, `UKR`.
- The tests are offline: `ruby tools/app_store_iap_metadata_test.rb`.
  `tools/local_ci.sh` runs them.

The credentials come from `.env`, as for the other commands. The JWT gem lives
in the main checkout's bundle. From a worktree, run with
`BUNDLE_GEMFILE=<main checkout>/Gemfile BUNDLE_PATH=<main checkout>/vendor/bundle`.

### `schedule-subscription-price`

The command finds the price point of `--base-price` in `--base-territory`,
then takes Apple's equivalent price in every other territory (the same values
as the App Store Connect dialog "Price by Country or Region"). Each
`--override TERRITORY=PRICE` replaces one territory. The command then creates
one price row per territory that sells the subscription, with `--start-date`
and the preserve choice. `--preserve-current-price` keeps the current price
for existing subscribers; `--no-preserve-current-price` moves them. You must
pass one of the two.

Experiment A, the owner decision of 13.11.2026 (dry-run):

```sh
bundle exec ruby tools/app_store_iap_metadata.rb schedule-subscription-price \
  --product com.alike.app.pro.monthly \
  --base-territory USA --base-price 9.99 --override USA=8.99 \
  --start-date 2026-11-26 --preserve-current-price \
  --snapshot Docs/price-snapshots/com.alike.app.pro.monthly-<date>.json
```

Each territory prints one line, then a summary. This dry run used the first
planned start date, 26.11.2026; the change that went live starts on 14.11.2026:

```text
DEU EUR current=6.99 new=9.99 start=2026-11-26 preserveCurrentPrice=true action=create
UKR USD current=6.99 new=11.99 start=2026-11-26 preserveCurrentPrice=true action=create
USA USD current=5.99 new=8.99 (override) start=2026-11-26 preserveCurrentPrice=true action=create
summary territories=175 create=175 unchanged=0 conflict=0
```

Actions:

- `create`: `--apply` creates this price row.
- `unchanged`: the same price point is already scheduled for the same date,
  or it is already the current price. Apple does not document whether the
  live `preserved` field echoes `preserveCurrentPrice`. If it differs, the
  line says so: check the preserve choice in App Store Connect.
- `conflict`: another price change is already scheduled for this territory.

`--snapshot PATH` writes the current price point of every territory to a JSON
file. Keep the snapshot of the day before the change in
`Docs/price-snapshots/`: the rollback after the start date needs it.
`Docs/price-snapshots/com.alike.app.pro.monthly-2026-11-13.json` holds the
monthly prices of 13.11.2026.

### Rollback of a price change

Before the start date, delete the scheduled rows. Rows already in effect are
never touched. Pass the start date of the scheduled change; this example uses
the date of the dry run above:

```sh
bundle exec ruby tools/app_store_iap_metadata.rb cancel-subscription-price \
  --product com.alike.app.pro.monthly --start-date <YYYY-MM-DD>
```

Experiment A started on 14.11.2026, so its rollback is the next step.

After the start date, schedule the old prices from the snapshot. The yearly
price does not change:

```sh
bundle exec ruby tools/app_store_iap_metadata.rb schedule-subscription-price \
  --product com.alike.app.pro.monthly \
  --prices-file Docs/price-snapshots/com.alike.app.pro.monthly-2026-11-13.json \
  --start-date <tomorrow or later> --preserve-current-price
```

Each command first prints the plan. Add `--apply` after the owner says "yes".
The App Store Connect path by hand is the same as for the change: Alike Pro
Monthly → Subscription Prices → "+" → "Plan Subscription Price Change".

### `upload-win-back-offer`

The command creates one win-back offer with an offer price in every territory
that sells the subscription. The offer price comes from `--base-territory`,
`--base-price` and Apple's equivalents, with `--override` as above. A
`FREE_TRIAL` offer has no prices.

| Option | API attribute | Values |
| --- | --- | --- |
| `--offer-id` | `offerId` | Letters, digits, `.` and `_`, up to 100. Must be new. |
| `--reference-name` | `referenceName` | Letters, digits, spaces, `.` and `_`, up to 65 |
| `--offer-mode` | `offerMode` | `PAY_AS_YOU_GO`, `PAY_UP_FRONT`, `FREE_TRIAL` |
| `--duration` | `duration` | `THREE_DAYS` … `ONE_YEAR` |
| `--period-count` | `periodCount` | Number of offer periods |
| `--paid-months` | `customerEligibilityPaidSubscriptionDurationInMonths` | 1–24, 36, 48, 60 |
| `--since-min`, `--since-max` | `customerEligibilityTimeSinceLastSubscribedInMonths` | Months since the subscription ended |
| `--wait-months` | `customerEligibilityWaitBetweenOffersInMonths` | 2–24, optional |
| `--start-date`, `--end-date` | `startDate`, `endDate` | Start after today; end at least 3 days after start, optional |
| `--priority` | `priority` | `NORMAL` (default), `HIGH` |
| `--promotion-intent` | `promotionIntent` | `NOT_PROMOTED` (default), `USE_AUTO_GENERATED_ASSETS` |

Example for Experiment C. The values are an example, not a decision:

```sh
bundle exec ruby tools/app_store_iap_metadata.rb upload-win-back-offer \
  --product com.alike.app.pro.monthly \
  --offer-id alike.winback.monthly.1 --reference-name "Win back monthly 1" \
  --offer-mode PAY_AS_YOU_GO --duration ONE_MONTH --period-count 1 \
  --base-territory USA --base-price 1.99 \
  --paid-months 1 --since-min 1 --start-date 2026-11-26
```

The plan prints the offer, one `offer_price` line per territory and
`action=create`, `unchanged` (an offer with this offer id, the same values and
the same price in every territory exists) or `conflict` (the offer id exists
with other values or other prices). An option you leave out, such as
`--end-date`, must be empty on the live offer too.

### Rollback of a win-back offer

No command deletes an offer. To stop the offer, open App Store Connect → Alike
Pro Monthly → Win-Back Offers, then end or delete the offer. The API
equivalents are `PATCH /v1/winBackOffers/{id}` with an `endDate` and
`DELETE /v1/winBackOffers/{id}`.

## Creating the lifetime product

`create-lifetime-product` creates the non-consumable
`com.alike.app.pro.lifetime` in App Store Connect. It follows the same rules as
the price commands above: a dry run by default, `--apply` only after the
owner's "yes" in chat, a safe re-run, and no write when any step is a conflict.

```bash
bundle exec ruby tools/app_store_iap_metadata.rb create-lifetime-product --family-sharing no
```

- `--family-sharing yes|no` is required and has no default. The owner decides
  it for Experiment B. Do not use `yes` before that decision: Apple does not let
  you turn Family Sharing off again.
- `--base-territory` and `--base-price` default to `USA` and `49.99`.
- `--screenshot` defaults to `Docs/images/review/11-paywall-lifetime.png`
  (added by solokha-o/Alike#295). The
  `ALIKE_IAP_REVIEW_SCREENSHOT_PATH` variable does not apply: it is the
  subscription screenshot.
- The reference name and the localizations come from the generated IAP
  metadata (`consumables`), so from `Alike.storekit`. Run
  `tools/prepare_app_store_upload_bundle.py` first. The command refuses a name
  outside 2-30 characters, a description outside 1-45 characters, and any
  subscription word in the 12 languages.

The plan has one line per step, in the order `--apply` writes them:

| Step | Endpoint | Unchanged when |
| --- | --- | --- |
| product | `POST /v2/inAppPurchases` | `NON_CONSUMABLE`, same `familySharable`, same reference name |
| version | `POST /v1/inAppPurchaseVersions` | a draft (`PREPARE_FOR_SUBMISSION`) or a later version exists |
| localization (one per locale) | `POST /v2/inAppPurchaseLocalizations`, related to the version | same name and description. A locale only in App Store Connect stays, unless it uses a subscription word |
| price schedule | `POST /v1/inAppPurchasePriceSchedules` | base territory `USA`, one manual price at 49.99, no start date and no end date |
| availability | `POST /v1/inAppPurchaseAvailabilities` | all territories from `GET /v1/territories`, `availableInNewTerritories=true` |
| review screenshot | `POST /v1/inAppPurchaseAppStoreReviewScreenshots` | same MD5 checksum, delivery state not `FAILED`. A record with no checksum or state `FAILED` is an unfinished upload: `--apply` deletes it and uploads again |

Localizations belong to an In-App Purchase version. Apple deprecated the
product-level `POST /v1/inAppPurchaseLocalizations`, which `upload-localizations`
still uses for the existing products. The command writes the localizations into
the draft version and creates the draft if the product has none. A version past
the draft state is read-only: a locale that it lacks or holds differently is a
conflict, to change through a new version in App Store Connect.

The price schedule has one manual price, in the base territory, with no start
or end date. App Store Connect then prices the other 174 storefronts itself and
keeps them equalized when exchange rates and taxes change. Before the product
exists, the dry run cannot resolve the price point: the plan says so, and
`--apply` resolves it after it creates the product. A failure in the middle
names the steps already created. Run the command again: those steps show as
`unchanged`.

API reference, checked on 10.12.2026:

- [Create an in-app purchase](https://developer.apple.com/documentation/appstoreconnectapi/post-v2-inapppurchases)
- [List all in-app purchases for an app](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-apps-_id_-inapppurchasesv2)
- [Working with In-App Purchase versions](https://developer.apple.com/documentation/appstoreconnectapi/working-with-in-app-purchase-versions),
  [list versions](https://developer.apple.com/documentation/appstoreconnectapi/get-v2-inapppurchases-_id_-versions),
  [create a version](https://developer.apple.com/documentation/appstoreconnectapi/post-v1-inapppurchaseversions),
  [list a version's localizations](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-inapppurchaseversions-_id_-localizations)
- [Create an In-App Purchase localization (v2)](https://developer.apple.com/documentation/appstoreconnectapi/post-v2-inapppurchaselocalizations)
- [List in-app purchase price points](https://developer.apple.com/documentation/appstoreconnectapi/get-v2-inapppurchases-_id_-pricepoints)
- [List equalized price points](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-inapppurchasepricepoints-_id_-equalizations)
- [Create an in-app purchase price schedule](https://developer.apple.com/documentation/appstoreconnectapi/post-v1-inapppurchasepriceschedules)
- [Read the price schedule](https://developer.apple.com/documentation/appstoreconnectapi/get-v2-inapppurchases-_id_-iappriceschedule),
  [its base territory](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-inapppurchasepriceschedules-_id_-baseterritory)
  and [its manual prices](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-inapppurchasepriceschedules-_id_-manualprices)
- [List territories](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-territories)
- [Create in-app purchase availability](https://developer.apple.com/documentation/appstoreconnectapi/post-v1-inapppurchaseavailabilities),
  [read it](https://developer.apple.com/documentation/appstoreconnectapi/get-v2-inapppurchases-_id_-inapppurchaseavailability)
  and [its territories](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-inapppurchaseavailabilities-_id_-availableterritories)
- [Create an App Store review screenshot](https://developer.apple.com/documentation/appstoreconnectapi/post-v1-inapppurchaseappstorereviewscreenshots)
- [Set a price for an in-app purchase](https://developer.apple.com/help/app-store-connect/manage-in-app-purchases/set-a-price-for-an-in-app-purchase)
  (automatic equalization)

### Rollback of the lifetime product

Fix a wrong step in place. Do not delete the product to start again:

- A product ID can never be used again in the same app, even after the
  product is deleted
  ([In-app purchase information](https://developer.apple.com/help/app-store-connect/reference/in-app-purchases-and-subscriptions/in-app-purchase-information/)).
  A deleted `com.alike.app.pro.lifetime` means a new ID in
  `SubscriptionCatalog`, the StoreKit file and an app release.
- Family Sharing cannot be turned off after it is on
  ([Explore Family Sharing for In-App Purchases](https://developer.apple.com/videos/play/tech-talks/110345/)).

What to do for each step:

1. Localization: while the version is a draft, edit it in App Store Connect →
   In-App Purchases → Alike Pro Lifetime. After review, change it through a new
   version.
2. Price: set a new price in App Store Connect. A new
   `POST /v1/inAppPurchasePriceSchedules` replaces the schedule.
3. Availability: change the territories in App Store Connect. A new
   `POST /v1/inAppPurchaseAvailabilities` replaces the list.
4. Review screenshot: upload a replacement in App Store Connect. The UI
   replaces an uploaded screenshot but does not remove it. The command itself
   deletes only an unfinished upload (no checksum, or state `FAILED`).
5. The whole product, only before it was ever submitted for review: delete it
   in App Store Connect (`DELETE /v2/inAppPurchases/{id}`), and accept the
   loss of the product ID. After approval, remove it from sale instead.

The paywall offers lifetime only when `PaywallFeatureFlags.showsLifetimeOption`
is on, so a product in App Store Connect changes nothing for users while the
flag is off.

## App Store Connect setup

1. Create one auto-renewable subscription group named **Alike Pro**.
2. Create the yearly and monthly products with the exact identifiers above.
3. Set yearly above monthly in the subscription level order.
4. Configure the intended US prices and localize each storefront in App Store
   Connect as release markets are added. Add all seventeen product
   localizations from the table above — en-US, uk, de-DE, fr-FR, es-ES, es-MX,
   pt-BR, it, nl-NL, pl, tr, zh-Hant, ar-SA, en-GB, en-CA, en-AU and fr-CA —
   either by hand or with
   `tools/app_store_iap_metadata.rb upload-localizations` once the products
   exist, then confirm with `status`, which reports `localizations=N/17` and
   names any missing locale, because skipped locales do not fail the upload
   run.
5. Add a seven-day free-trial introductory offer to yearly only. Eligibility is
   determined by StoreKit per subscription group.
6. Supply review information and submit the products with the app version that
   first exposes the paywall.

App Store Connect is authoritative for sandbox and production commerce. The
checked-in StoreKit configuration is authoritative for deterministic local
development and simulator QA.

## Local QA

The `Alike-VerboseLogs` and `Alike-DebugVerboseLogs` launch schemes use
`Alike/Configuration/Alike.storekit`; use one of them for subscription QA. The
`Alike` scheme runs Release with no StoreKit configuration attached, so its
purchases go to the real StoreKit sandbox. Xcode's StoreKit transaction
manager can reset transactions and simulate interrupted purchases, Ask to Buy,
billing retry, renewals, expiration, revocation, and refunds. Change those
controls only for the scenario under test and restore their defaults afterward.

| Scenario | Setup and expected result |
| --- | --- |
| Yearly purchase | Eligible account sees a seven-day trial; verified purchase grants premium and records the yearly product ID. |
| Monthly purchase | Purchase has no trial; verified purchase grants premium and records the monthly product ID. |
| Cancellation | Cancel the purchase sheet; outcome is cancelled and premium state does not change. |
| Pending purchase | Enable Ask to Buy or interrupted purchasing; outcome remains pending and access is not granted before verification. |
| Restore | Reset app state without deleting StoreKit transactions, restore purchases, and verify premium returns. |
| Renewal | Advance StoreKit time and confirm a verified renewal keeps premium active. |
| Expiration | Disable renewal or expire the transaction and confirm entitlement refresh removes premium. |
| Revocation/refund | Revoke or refund the transaction and confirm entitlement refresh removes premium. |
| Upgrade | Buy monthly, then yearly; yearly becomes the active higher-level entitlement. |
| Lifetime | Run a Debug build with `Alike.storekit` and `-ShowLifetimeOption`: the paywall shows a third card ("One-time purchase", $49.99) and the third disclosure paragraph. Premium has no expiration date, outranks an active subscription. A refund removes the lifetime entitlement; Premium then stays only while a subscription is active. |
| Trial eligibility | Use a clean transaction history to test the trial, then repurchase in the same group and verify the trial is no longer offered. |

Before release, repeat purchase and restore checks with sandbox products from
App Store Connect; a local StoreKit pass does not validate server-side product
availability or review configuration.
