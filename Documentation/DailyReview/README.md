# Daily review

Implemented 2026-12-08. The home screen shows a compact review card below the metric rings and above the coach. Opening marks its date as read and presents a scrolling full-screen report with a top-right Close button. No email is sent.

Settings → Daily review enables the card (default on), an optional local morning reminder (default off), and its hour (default 08:00, selectable 04–23). The reminder asks the user to review saved records, not that synchronization is complete. It shares ReminderService authorization, cancellation and account-access guards.

A BGProcessing request has an earliest date at the next local 04:00; iOS chooses whether/when it runs. App activation and the active dashboard refresh the report too. Before 04:00 the last completed report day is retained. After 04:00 the previous calendar day is selected. Opening the app does not interrupt the user with a report modal.

Reports are recomputed from persisted local records and cached locally after generation. Late synchronization and corrected meal records can update them. The cache is not an immutable historical archive. Current goals are explicitly labelled; historical goal snapshots are not substituted silently.

Daily metric selection keeps providers separate; automatic mode prefers Garmin, otherwise one unambiguous Apple source. Missing or ambiguous metrics are omitted or labelled unavailable, never assumed zero. Energy requires both expenditure metrics from the same source and complete meal analyses. Drinks remain separately logged, clearly stated. Water uses historical LocalWater L2 records, with the existing dated water preference as fallback. Sleep belongs to the recorded wake day. Body Battery is the selected day's last saved value, not today's live value. Resting-heart-rate comparisons need at least three prior days from the same source/version. No medical diagnosis or extreme absolute heart-rate threshold is introduced.

Attention flags are product heuristics: water below 30% of current goal, steps below 50%, Body Battery <=20, resting rate outside +/-15% of a personal reference, sleep below 60% of current goal, or recorded deficit above 150% of the chosen deficit goal. Missing water/meal records are review prompts, not proof of insufficient intake. The screen includes a reminder to synchronize missing data.

Validation: generic iPhone Debug build passed; standalone schedule tests cover 03:59/04:00, year changes, leap day and daylight-saving boundaries. Localization validation passes. Real-phone visual review, actual OS background delivery and notification receipt still require device testing. Future email delivery needs a separate explicitly enabled service and is not implemented here.
