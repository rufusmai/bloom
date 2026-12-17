# Product direction

> Draft by Claude, from this repo's docs and recent issues. Correct anything that's wrong, delete this note, then merge: until then, the agents file ideas without it.

The agent team (rufusmai/agent-ops) reads this before it files ideas or builds anything here, and it's the yardstick for your own `/triage`. Edit it whenever your priorities change; the next run follows it. Keep it short: a few lines per section beat a long document.

## Who it's for

People who track their cycle and care about privacy, on iPhone first.

## Right now

1. Logging and predictions people trust: quick daily logging, and predictions that are honest about their uncertainty.
2. Getting data in and out: onboarding with the Apple Health import, and export and import, so nobody is locked in.
3. Glanceable information: widgets and reminders that keep the privacy promise.

## Welcome anytime

- Accessibility (VoiceOver, Dynamic Type) and a German translation for every string.
- BloomKit tests and prediction quality.

## Not now

- Anything with network calls, accounts, analytics or third-party dependencies.
- The Android app and the web landing page: planned, but the owner starts those.
- Medical advice, or anything that sounds like contraception.

## Principles

- Local-first: data never leaves the device unless the user exports it.
- bloom is not a contraceptive: keep the disclaimer wherever fertility predictions show.
- Prediction and domain logic live in BloomKit with tests; the app only maps and displays it.
