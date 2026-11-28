# MyMoney design system (v5)

Concept: "Calm money". The ring from the app icon is the one signature shape.

## Colour (same meaning everywhere)
- Cobalt (brand, buttons, links) - Theme.accent
- Mint - money in, paid, success - DS.mint
- Violet - savings and goals - DS.violet
- Amber - due within 3 days - DS.warning
- Red - overdue only - DS.danger
- Each category has its own symbol and colour (Cat.style), like iOS Settings icons.

## Type
- Every amount: SF Rounded with steady (monospaced) digits - DS.figure(size)
- Section headings sit above cards: Title 3, bold (like Health and Fitness)
- Row title: Body semibold. Row detail: Footnote, secondary.

## Shape and spacing
- 4-point grid: 4, 8, 12, 16, 20, 28 (DS.Space)
- Corner radius: hero 32, card 26, inner 16 (DS.Radius), continuous corners
- Content is capped at 720 pt and centred on iPad and Mac

## Motion
- Snappy (taps), Smooth (layout changes), Bouncy (ticks, success), Slow (rings filling)
- Everything respects Reduce Motion.

## Screens
- Home: date line, hero (safe to spend + ring + income/spent/saved), overdue banner,
  swipeable bill cards, goals with mini rings, recent activity.
- Bills: paid-this-month ring, Upcoming / Paid / All switch, "What you pay for" stacked bar.
- Spending: month switcher, total vs last month, interactive ring chart, days with daily totals.
- Savings: hero with overall ring, one card per goal with a large ring.
