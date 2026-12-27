# Voice packs

A voice pack is one JSON file that brings a voice to Inglenook. It holds numbers and a few words. It never holds a recording or code.

Inglenook doesn't host, list or sell packs, and it can't make one from a recording. You pick a file, Inglenook checks it on your device, and it is kept in the vault on that device. Settings, Voice lists it, to change or delete.

## Whose voice

Only use your own voice, or the voice of someone who has agreed to it. Don't copy a famous person, a character or anyone who hasn't said yes. Inglenook asks you to confirm this before a pack is added, and keeps the date.

## The file

| Field | Needed | What it holds |
| --- | --- | --- |
| `format` | Yes | `"inglenook-voice"` |
| `version` | Yes | `1` |
| `name` | Yes | Up to 30 letters. Name it for how it sounds |
| `style` | Yes | 256 numbers for the speech model, each from -2 to 2 |
| `accent` | No | `"british"` (the default) or `"american"` |
| `pace` | No | 0.8 to 1.25. The default is 1 |
| `pitch` | No | 0.92 to 1.08. The default is 1 |
| `manner` | No | `"plain"` (the default), `"crisp"`, `"courteous"`, `"warm"`, `"calm"` or `"bright"` |
| `openers` | No | Up to 8 phrases said before some answers |
| `closers` | No | Up to 8 phrases said after some answers |

```json
{
  "format": "inglenook-voice",
  "version": 1,
  "name": "Bright and brisk",
  "accent": "british",
  "pace": 1.0,
  "style": [0.012, -0.204],
  "openers": ["Here we go."],
  "closers": ["Off you pop."]
}
```

The example is cut short: a real `style` has all 256 numbers. They are a Kokoro-82M voice row, the model Inglenook speaks with.

## Phrases

A phrase is up to 40 letters. It may use letters, commas, full stops, exclamation marks, apostrophes and hyphens. Inglenook refuses a pack with a phrase that:

- holds a number, a link or a question
- names someone in the family, a day, or another assistant
- says something was done, or asks for a tap, a code or money
- touches on health, harm or bad news

Phrases are only spoken. They are never on the screen and never sent to an AI. Every answer is still said word for word.

## Limits

A file may be up to 100 KB, and Inglenook keeps up to 5 packs.
