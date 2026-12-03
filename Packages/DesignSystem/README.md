# DesignSystem

Shared UI tokens and components for every screen.
It holds spacing, corner radius, animations, buttons, photo grid layout, and the Alike mascot reaction view.
Lottie plays the mascot animations.

- **Category:** Foundation (see `Docs/adr/0004-package-dependencies.md`)
- **Responsibility:** Give one visual language to all feature packages.
- **Main public types:** `Spacing`, `CornerRadius`, `Animations`, `MotionPreference`, `PrimaryButton`, `AlikeReactionView`, `PhotoGridColumnsPicker`
- **Depends on:** Core; remote: `lottie-spm` (airbnb)
- **Does not do:** Contain feature logic, navigation, or data access.

## Motion

Every animation has a job: feedback, a spatial link, a state change, or a smooth
change instead of a jump. Do not animate frequent actions only for decoration.

- Use the `Animation.app…` tokens in `Animations.swift`. Do not add new numbers in views.
  `Animations.springBouncy`, `.quick`, and `.smooth` are deprecated duplicates.
- Keep UI animations at 300 ms or less: taps 100–160 ms, cards and banners 200–300 ms,
  zoom transitions use the system duration.
- Animate only opacity, scale, and offset. Do not animate the `frame` of large lists.
- Never scale from 0. Start from 0.95–0.98.
- Use springs or `snappy`, so a new gesture can interrupt the animation.
- Respect Reduce Motion through one helper, not a manual check:
  - `.alikeAnimation(_:value:)` instead of `.animation(_:value:)`;
  - `.alikeTransition(_:)` instead of `.transition(_:)` (falls back to `.opacity`);
  - `alikeWithAnimation(_:reduceMotion:_:)` instead of `withAnimation` in actions;
  - `MotionPreference.animation` / `.transition` when the view already holds the flag.
- Out of scope: tab switches, toolbar buttons, scrolling, and stagger on frequent screens.
