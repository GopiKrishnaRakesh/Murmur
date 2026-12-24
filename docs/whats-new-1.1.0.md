# What's new in Murmur 1.1.0

Three new features, and all of them stay on your Mac.

## Custom vocabulary and replacements
*Settings → Vocabulary*

- **Custom words.** Add names, products and jargon (for example "Kubernetes", "Rakesh" or "WhisperKit"). Murmur passes them to Whisper as its conditioning prompt, and to Apple Speech as contextual strings, so they're recognised more often. Murmur also keeps your exact spelling and capitals ("iphone" becomes "iPhone").
- **"Say X → type Y" replacements.** For example "my email" becomes `you@example.com`, and "new paragraph" becomes `\n\n`. They run after filler removal. Matching ignores case, works on whole words only, and prefers the longest phrase. Each rule can be switched on or off. Type `\n` for a line break or `\t` for a tab. Leave the right-hand side empty to delete a phrase.

## Searchable dictation history
*Settings → History*

- Each dictation is saved with its time and the app it was typed into, in `~/Library/Application Support/Murmur/dictation-history.json`.
- Search across text and app names. The search ignores case and accents, and every word must match.
- Copy any entry again with one click, delete single entries, or clear everything (after a confirmation).
- Entries are deleted automatically after 1, 7, 30 (default), 90 or 365 days, or never.
- History can be switched off completely.

## Per-app style
*Settings → App Styles*

- Formatting follows rules based on the app you're dictating into:
  - **Casual** (default for Slack, Messages, Discord, WhatsApp and Telegram): no trailing period, and the first word is lowercase. "I", acronyms, mixed-case words and your custom words keep their capitals.
  - **Formal** (default for Mail and Outlook): sentence case, a capital "I", and terminal punctuation. A short sign-off line such as "Best regards," is left as you said it.
  - **Standard**: your global settings.
- Add the app you last used with one click, change a rule's style, remove rules or reset them to the defaults. You can also turn the feature off.
- The style is fixed when dictation starts, so live typing stays stable if you switch apps mid-sentence.

## Under the hood
- New `TextPostProcessor` (pure and unit-tested) runs after `FillerFilter`, in this order: replacements, vocabulary casing, then style.
- New `DictationHistoryStore` (JSON, ISO-8601 dates, capped at 5,000 entries).
- More unit tests for replacements, vocabulary, styles, history and the new settings.
