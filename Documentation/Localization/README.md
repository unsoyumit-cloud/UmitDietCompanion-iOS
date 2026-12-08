# Turkish and English localization

The first localization package ships English and Turkish with an immediate Settings → Language override. System default resolves the preferred iPhone language to Turkish or English. SwiftUI receives the selected locale; persisted enum raw values, food identifiers, entered names and API numeric formats remain unchanged.

Resources: `Localizable.xcstrings`, localized `InfoPlist.strings`, and `RuntimeTurkish.json` for already formatted coaching and reminder messages. `TurkishTranslations.tsv` is the editable translation inventory; the String Catalog is the shipped resource. Keep both in sync when editing translations.

Validation: `python3 Scripts/Validation/check_localization.py` checks both languages, format placeholder parity, runtime captures and permission resources. Generic iPhone Debug build passed on 2026-12-08. Compiled app contains both en.lproj and tr.lproj Localizable.strings and InfoPlist.strings.

## Remaining release checks

- Review both languages on a real phone, including large text and quantity/unit pickers. Simulator UI validation has not been completed.
- AI-generated food names and clarification language still depend on the deployed service; this package does not change the live service. The local backend worker file was empty at inspection, so it was left untouched.
- Audit remaining dynamic strings, chart labels and Foundation date formatting outside SwiftUI. Not every generated message is translated yet.
- Food library names retain their source names; user-entered names are preserved. Native authorization screens follow the system/app language rather than the in-app override.
- Before App Store submission, complete the remaining localization audit, privacy/support links, privacy disclosures, production configuration, release signing and device testing. No upload or submission has been performed.
