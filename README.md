# Offline Mela/Bazaar POS — a till for a craft-fair stall with no signal

A stall at a mela, haat, bazaar or OTOP fair takes a big share of the year's sales in four
days, on a field with one bar of signal. This is a point of sale for exactly that: tap the
goods, take **cash, UPI or GCash**, hand over a **GST/HSN or BIR-style receipt** (headed *Invoice* for a VAT sale), track
**stock sold per stall**, and at the end of the day **count the cash box against the
register**. Nothing waits on a connection, because nothing ever leaves the phone.

Explainer site: **[docs/index.html](docs/index.html)** ·
part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/).

## What it does

- **Sells with no signal.** Write down what you brought — a name, a price, how many were
  loaded — and the till becomes a grid of those things. One tap puts one on the counter;
  the total is always on screen.
- **Takes cash, UPI, GCash or a card/transfer**, and splits a single bill across two of
  them. For cash, type what the customer handed over and it works out the change — the
  receipt still records the bill, not the note.
- **Numbers every document.** One unbroken series per register (`S1-0001`, `S1-0002`, …),
  shared by receipts, refunds and cancellations, because a correction is a document too.
- **Prints a plain-text receipt** at 32 or 42 characters — the width of a cheap thermal
  roll — with the stall's name, address and registration number, each line's HSN/SAC or
  product code, and the tax split the regime expects.
- **Corrects by appending, never by editing.** Rang something up twice? *Cancel* it: the
  receipt stays in the journal with a numbered cancellation against it and stops counting.
  A return? A numbered *credit note*, priced from the original receipt, so the customer
  gets back exactly what they paid even if the price has changed since.
- **Counts stock per stall.** Brought, sold, left, per line — derived from the receipts
  and net of refunds. Sell more than you wrote down and it says *oversold* rather than
  quietly showing zero.
- **Closes the day against a count.** Expected cash (float + cash taken − cash refunded)
  and the expected total for each payment app, against what you actually counted — to the
  paise, per method. A method you leave blank is recorded as *not counted*, which is not
  the same as counting zero. Once a day is closed, nothing in it can change.
- **Exports what you need back on a signal.** Sales line by line, tax by rate, and stock
  and takings as CSV, plus a plain-text summary and the whole register as JSON.
- **Offline, private, no account.** No sign-up, no server, no analytics, no fonts or
  scripts from anywhere, and **no network calls of any kind** — a test in this repository
  fails the build if that ever changes.

## Who it's for

Artisans and small producers who sell at exhibitions, melas, bazaars, haats and OTOP events
in India and the Philippines, and who today sell out of a bag and a notebook — because no
cloud POS works on a field with no signal, and no stall wants a subscription for four days
of trading a year.

Built for that stall: one hand, a cheap phone or tablet propped on a box, bright sun, a
queue of three. Large tap targets, large numbers, no tutorial, works in aeroplane mode.

## The named rules it implements

| Rule | What the app actually does |
| --- | --- |
| **GST (India)** — tax-invoice fields, and the CGST/SGST vs IGST split | Prints the supplier's name, address and GSTIN, an invoice number from one unbroken series, the date, each line's HSN/SAC code, the taxable value and tax by rate slab, and the buyer's name and GSTIN when they ask for them. Splits tax into CGST + SGST for an intra-state supply, or charges IGST when the place of supply is another state (a per-sale switch). **Rates are entered by you**, per product. |
| **HSN / SAC codes** | A free-text field on each catalogue line, copied to the receipt and the exports verbatim. The app never guesses a code. |
| **BIR invoice (Philippines)** — RA 11976 and [RR 7-2024 as amended by RR 11-2024](https://www.grantthornton.com.ph/insights/articles-and-updates1/tax-notes/clarification-on-the-invoicing-requirements-per-rr-no-7-2024-as-amended-by-rr-no-11-2024/), from 27 April 2024 | The invoice is the sales document for goods and services; an official receipt is only a supplementary proof of payment and does not support the buyer's input VAT, so a VAT sale is headed **Invoice**. Prints the business name, address and TIN, a serial number from the same unbroken series, the date and time, the lines, the VAT, the buyer's name and TIN when given, and whatever footer wording you enter. **The print-out is not itself a BIR-registered invoice** (that needs an Authority to Print or a registered CAS/POS, which this app is not) — see *Scope and accuracy*. |
| **UPI / GCash reconciliation** | Every tender is recorded against its method with an optional reference, and the day close compares the register's figure for each method against what you counted in that app — separately, so an over on one and a short on another cannot cancel out unnoticed. |

No section number, form number, rate, threshold or deadline is hard-coded anywhere in this
app, except one warning: a GST rate saved at 12% or 28% is flagged because those slabs ended
for most goods on 22 September 2025. Every rate is a field you fill in, labelled *check
current rules*, because rates and slabs change and a tool that guesses them is worse than
one that asks.

## The money arithmetic

A till is a money record, so the arithmetic is the product. Three rules, each covered by
tests in [`test/`](test):

1. **Integers only.** Every amount is a whole number of paise or centavos in an `int`
   ([`lib/domain/money.dart`](lib/domain/money.dart)). Nothing in the app is ever a
   floating-point number, so a day of sales added up cannot drift. Tax rates are whole
   **basis points** for the same reason: 18% is `1800`, 2.5% is `250`.
2. **One rounding rule.** Every percentage goes through `mulDivRound`, which rounds half
   away from zero in integers. There is nowhere else a fraction of a paise can be lost.
3. **Printed figures add up.** Tax is computed once per line, on the line's whole amount —
   never per unit and multiplied — and a total is the sum of the lines printed above it,
   never a fresh percentage of the subtotal. On a tax-inclusive receipt the taxable value
   is derived and the tax is the remainder, so net + tax equals the tag price exactly;
   CGST and SGST are a half and the remainder, so they always add back to the tax even
   when it is an odd number of paise.

A worked example — two vases at ₹450 inclusive of 5% GST, a refund, and the close — is on
the [explainer page](docs/index.html), and the same figures are asserted in
[`test/tally_test.dart`](test/tally_test.dart) so the page and the code cannot drift apart.

## Install and run

Flutter 3.44 or newer with Dart 3.12.

```sh
flutter pub get
flutter run                 # on a connected phone, tablet or emulator

flutter test                # the money, tax, journal and tally rules
flutter analyze
dart format --output=none --set-exit-if-changed .

flutter build apk --release # Android
flutter build ios --release # iOS, on a Mac with Xcode
```

The released app declares **no permissions at all** — not even `INTERNET`. (Flutter's
debug and profile manifests keep an `INTERNET` permission so that `flutter run` can hot
reload over the network; it is not in the release build, and the app would have nothing to
do with it if it were.)

## How it is put together

```
lib/domain/   pure Dart — no Flutter import anywhere in here
  money.dart     minor units, integer rounding, parsing and formatting
  tax.dart       GST / VAT / none, inclusive or exclusive, the CGST-SGST-IGST split
  catalog.dart   what the stall brought
  sale.dart      the journal's entries: receipts, credit notes, cancellations
  cart.dart      the counter and the tender, before anything is rung up
  register.dart  the whole document, and every rule about what may enter the journal
  tally.dart     trading days and the day-close reconciliation
  receipt.dart   the paper-roll receipt, as text
  export.dart    the CSVs and the summary
  stored.dart    reading a stored document without trusting its types
lib/data/     the phone's storage, and the one notifier the screens listen to
lib/ui/       the till, the receipts, the stock, the day close, the settings
```

`lib/domain` is the product; everything above it is a view of it. A test
([`test/domain_purity_test.dart`](test/domain_purity_test.dart)) fails the build if a
Flutter, platform or network import ever appears there.

Three dependencies, each doing something the app cannot do itself:
`shared_preferences` (the phone's own key-value storage), `share_plus` (the phone's share
sheet, for handing an export to an email or chat app), and `flutter_lints` for the
analyzer. There is no state-management package: the app has one piece of shared state and
uses one `InheritedNotifier`.

## Scope and accuracy

**What this app does not do:**

- **No cloud sync and no backend.** The register lives on one phone. It cannot be opened on
  a second phone, two people cannot sell from it at once, and there is **no automatic
  backup** — if the phone is lost, wiped or reset, the fair's record goes with it. The
  exports are the only backup, and you have to remember to take them. Export at the end of
  every day, not the end of the fair. "Syncing once back online" means, honestly, *files
  you carry*.
- **Not an accredited fiscal device.** In the Philippines, a BIR *Permit to Use* or
  accreditation for a computerised accounting system / POS — and the receipt wording and
  serial ranges that come with it — are things you apply for and enter yourself. This app
  prints the footer text you type and generates no permit, accreditation or ATP number. In
  India it is not GST return-filing software and files nothing with anyone. **Check current
  rules** for what your registration requires.
- **It knows no tax rates**, deliberately. Deciding that a product is 5%, 18% or exempt, or
  that your turnover means you charge nothing at all, is yours. Since 22 September 2025
  ([Notification 9/2025-Central Tax (Rate)](https://www.simpletaxindia.net/2026/12/next-gen-gst-20-december-2026-process.html))
  the main GST slabs are 5% and 18%, and listed handicrafts such as HSN 6912 are 5%
  ([Notification 13/2025](https://taxguru.in/goods-and-service-tax/govt-notifies-igst-rates-handicrafts-artware-jewellery-wef-22nd-sep-2025.html);
  sources checked 22 December 2026; a sale before 22 September 2025 was taxed at the old rate). A
  product or default still at 12% or 28% under GST is flagged in the catalogue and settings
  for you to check; the app does not change it.
- **No printer driver.** The receipt is plain text; getting it onto paper means copying or
  sharing it into your thermal printer's own app.
- **No barcode scanning, no customer database, no discounts, no loyalty, and no fractional
  quantities** — a stall sells whole pieces and packets, so a quantity is a whole number.
- **Stock counts down from a "brought" figure you type.** Restocking mid-fair means editing
  that figure. The catalogue is settings; the receipts are the record, and they are the
  only thing the app treats as unchangeable.
- **It records what you ring up.** A sale taken in cash and never entered is invisible to
  the day close — which is exactly why the close compares the box with the register instead
  of trusting either on its own.

## Licence

MIT — see [LICENSE](LICENSE). Part of
[Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/), open-source software
for micro and small businesses in India and the Philippines.
