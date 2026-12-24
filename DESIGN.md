---
name: HealthComp
description: Private seven-day Activity matches, staged like a title fight.
colors:
  you-fill: "#F2A100"
  you: "#111111"
  you-dark: "#F2A100"
  on-you-fill: "#111111"
  spotlight: "#FFE3AE"
  ring-move: "#FA114F"
  ring-exercise: "#62B800"
  ring-exercise-dark: "#A6FF00"
  ring-stand: "#00A9BF"
  ring-stand-dark: "#00FFF6"
  mark-move: "#E4003A"
  mark-exercise: "#009A4E"
  mark-stand: "#0072BC"
  sleep: "#5856D6"
  sleep-dark: "#8E8BFF"
  ink: "#111111"
  ink-dark: "#F7F5EF"
  on-ink: "#FFFFFF"
  on-ink-dark: "#111111"
  ground: "#F1F0EB"
  ground-dark: "#000000"
  stage: "#121213"
  stage-dark: "#1B1B1D"
  panel: "#FFFFFF"
  panel-dark: "#1B1B1D"
  control: "#E2E1D9"
  control-dark: "#2C2C30"
  segment: "#FFFFFF"
  segment-dark: "#4A4A50"
  secondary: "#5E5E62"
  secondary-dark: "#B1AFA8"
  tertiary: "#6B6B70"
  tertiary-dark: "#96948E"
  faint: "#B8B8B2"
  faint-dark: "#4D4D52"
  hairline: "#E8E7E1"
  hairline-dark: "#2E2E32"
  track: "#E9E8E2"
  track-dark: "#343438"
  outline: "#D3D2CB"
  outline-dark: "#3F3F45"
typography:
  score:
    fontFamily: "SF Pro Compressed, system-ui, sans-serif"
    fontSize: "64px"
    fontWeight: 800
    lineHeight: 1
    fontFeature: "tnum"
  verdict:
    fontFamily: "SF Pro Compressed, system-ui, sans-serif"
    fontSize: "60px"
    fontWeight: 800
    lineHeight: 1
  section:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "20px"
    fontWeight: 700
    lineHeight: 1.25
  row:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "17px"
    fontWeight: 600
    lineHeight: 1.3
  body:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "15px"
    fontWeight: 400
    lineHeight: 1.33
rounded:
  inset: "16px"
  compact-button: "20px"
  card: "26px"
  button: "28px"
  stage: "30px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "20px"
  xxl: "24px"
components:
  button-primary:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.on-ink}"
    rounded: "{rounded.button}"
    padding: "12px 22px"
    height: "56px"
  button-secondary:
    backgroundColor: "{colors.control}"
    textColor: "{colors.ink}"
    rounded: "{rounded.button}"
    padding: "12px 22px"
    height: "56px"
  button-compact:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.on-ink}"
    rounded: "{rounded.compact-button}"
    padding: "9px 17px"
  card:
    backgroundColor: "{colors.panel}"
    rounded: "{rounded.card}"
    padding: "20px"
  stage:
    backgroundColor: "{colors.stage}"
    rounded: "{rounded.stage}"
    padding: "20px"
---

# Design System: HealthComp

## Overview

**Creative North Star: "The Scoreboard"**

HealthComp looks like the board above an arena, with the two people on it. A
match is always the same picture: your face, a slash, their face, and the score
under each in heavy compressed numerals. That picture stands on a black stage in
light mode and in dark mode. Everything around it is quiet: a warm page, white
cards, system text.

The mood is a title night, but the furniture is iOS. The drama lives in the
stage, the light and the set pieces. Lists, sheets, menus and settings look and
behave like the system's own.

It is not an Apple Fitness clone: rings appear only where they are a person's
real Activity rings. It is not licensed fight branding either: the title-fight
framing uses original art and wording only.

**Key Characteristics:**
- Faces first. Two large, untouched pictures and one slash say "match".
- One scoreboard. The same stage on Home, in a match, in widgets, in the Live
  Activity and on the watch.
- One comparison row: your number, a label, their number, and a bar that grows
  from the middle.
- Amber means you, and it is only ever seen bright: on black, or as a fill.
- One light. A warm spotlight stands behind whoever leads.
- System typeface only.

## Colors

### You and them
- **Amber** (`you-fill`): your score, your wins, your side of a bar and the ring
  around your picture. As text it appears only on black. On a light page your
  text is ink; amber is never darkened to make it readable.
- **Ink** (`ink`): the other person, primary text and primary buttons.

### Rings
- **Ring hues** (`ring-move`, `ring-exercise`, `ring-stand`) match Apple's
  Activity rings and mark a row about that ring. In light mode the green and
  cyan are deepened so that a small marker still reads.
- **Mark hues** (`mark-*`) belong to the logo and the belt.
- **Sleep** (`sleep`): a night, in a match that counts sleep.

### Surfaces
- **Ground**: the page. Warm grey in light mode, black in dark mode.
- **Card** (`panel`): white on the ground, or one tone up in dark mode.
- **Sheet**: in dark mode a sheet is one tone up, as on iOS: every surface has a
  `raised` value that applies inside a sheet, so its edge stays visible.
- **Stage** (`stage`): the black surface of a live match, a score, a person or
  the belt. Content on a stage always uses the dark palette.
- **Spotlight** (`spotlight`): a soft warm light on a stage. It is a light, not
  a colour for shapes.

### Named Rules
**The Bright Amber Rule.** Amber text on black, amber fill anywhere, never brown.

**The Neutral Action Rule.** Primary buttons are ink. Colour is not spent on
calls to action.

**The Untouched Picture Rule.** A person's picture is cropped to a circle and
nothing else. No tint, no greyscale, no blend. A person who is behind is dimmed,
not recoloured.

## Typography

SF Pro for everything. SF Pro Compressed Heavy only for a score, a record or a
verdict ("You beat Sam"). Section titles are bold title 3; row titles are
headline; details are subheadline in the secondary grey.

Buttons and menu commands use title case, as iOS does: "Add Friend". Page titles,
section titles, rows and sentences use sentence case: "Match calendar". There are
no small capitals and no tracked labels. The only capitals are the belt's
"AND NEW" and "AND STILL".

A score has a slash: 2,211 / 2,039. A record has thin grey dashes: 6–3–1. Details
joined with a middle dot break at the dot when they do not fit (`DotText`).

Text uses Dynamic Type styles. Score sizes go through `@ScaledMetric`. At
accessibility sizes, side-by-side layouts stack with `AnyLayout`.

## Layout

iPhone in portrait. One navigation stack rooted at Home, no tab bar, one job per
screen. Detail lives in a pushed screen, a sheet or a ••• menu, and the one
primary action is pinned at the bottom over a soft fade (`pinnedFooter`). Content
fades into the page under the navigation bar (`pageEdge`), so a title never sits
on a black card. A sheet pins its title and its close button (`pinnedHeader`).
When the large heading is part of the content, the bar repeats it after it scrolls
away (`barTitle`).

Page gutter 16. Cards are 12 apart, 28 before a new section. Card padding 20
(`Theme.cardInset`). Rows are 64 to 74 high with a 46-point picture and a gap of
14, so every row title starts at the same place. Dividers run from the text to
the edge of the card. A note under a card is a footnote, 20 from the edge of the
screen. Every screen is checked at the largest text size, in light and in dark.

Home has one order for every format: what needs you, what is live, what is next,
recent results, history.

## Elevation & Depth

Tone, not shadow. A card is lighter than the page; a stage is black. Light is the
only effect: the spotlight behind the leader on a stage, stronger on a result.
Shadows are allowed under a floating control and under a reaction bubble.

## Shapes

Continuous corners: stage 30, large button 28, card 26, compact button 20, inset
16. Pictures are circles; bots are rounded squares. Against these soft shapes the
one hard shape is the 12-degree slanted bar: the divider between two people, the
week's days, comparison bars and row markers.

## Components

### Stage
`.stage(light:)` gives the black surface, the spotlight and the dark palette. Use
it for a live match, a person, a challenge and the belt. `CompetitionScoreStage`
is the full scoreboard; `CompetitionCompactStage` is a further match on Home. A
result, a recap, a badge, the welcome screen and every set piece use a whole
black page. A match that does not count the usual three rings says so before the
day: "Move only · Day 3 of 7".

### Comparison row
`CompetitionComparisonRow` is the only way to compare two numbers. The higher
number is bold ink, the lower is grey, and both bars share one scale.

### Rings
`ActivityRingsWell` holds Apple's own `HKActivityRingView` on black, one person to
a set, labelled with that person's picture. Do not draw anything else that looks
like an Activity ring.

### Person
`PersonAvatar` draws every picture. You wear the amber ring. The belt holder wears
the belt plate. A reaction is a small bubble on the picture of the person who
sent it. A winner is shown by their picture, so a past week leads with the person
who won it.

Where pictures overlap, the upper one cuts a thin gap out of the lower one
(`cutsOut` inside a compositing group), so the surface shows through. Do not draw
a ring in the surface colour. A toolbar ignores blend modes, so nothing overlaps
there: the request count sits beside the friends symbol. Names under pictures that
face each other share one size.

### Belt and medals
The belt, its four films and the badges are rendered from one 3D model set: gold,
enamel and leather under the same light. Do not draw them in vector. An unearned
badge is the same medal in plain stone. An earned medal turns under a finger and
is engraved on the back.

### Buttons
Primary is ink, secondary is the control tone, quiet is text only. A press dips
the opacity, scales to 0.97 and gives a light haptic tap. A disabled button goes
to the control tone and stays opaque.

### Widgets, Live Activity and watch
The same stage, pictures, slash and bars at a smaller size. Pictures come from
small files that the app writes to the App Group; without one, the first letter
stands in.

## Motion

- **Grow** (450 ms, one overshoot): a bar or a length, once.
- **Settle** (300 ms, no bounce): anything live that moves or resizes.
- **Sweep** (800 ms, smooth): the spotlight moving to a new leader, and a total
  that counts up.
- **Pop** (460 ms, small bounce): a picture or a bubble that arrives.
- **Scroll** (450 ms, smooth): a page that scrolls itself.
- **Fade** (200 ms): appearance, and what motion becomes under Reduce Motion.
- **Press** (140 ms): touch.
- **Late** (150 ms after 200 ms): what arrives after its cause.

A match card opens into its match with the system zoom transition.

### Set pieces
The match intro, the judges' decision, the belt films and the result are one
sequence, and each hands its last frame to the next screen. In the intro the two
pictures land either side of the slash, then fly to their places on the
scoreboard as the page opens along the slash. In the decision three judges count
up the total, the light goes out, and the winner grows into the picture at the
top of the result. Every set piece can be skipped with a tap, plays once, and has
a still version for Reduce Motion.

## Do's and Don'ts

### Do:
- **Do** start from the stage, the comparison row, the person row and the card
  before making a new component.
- **Do** make the faces and the score the largest things on the screen.
- **Do** keep words few: a title, a number, one line of detail.
- **Do** give every moving piece a still state for Reduce Motion.

### Don't:
- **Don't** put amber text on a light surface.
- **Don't** recolour, tint or mask a person's picture into another shape.
- **Don't** set labels in capitals or with extra tracking.
- **Don't** add a coloured background to a screen. The page is the ground or
  black.
- **Don't** draw a ring that is not somebody's Activity ring.
- **Don't** use anything that reads as a real fight promotion's graphics, name,
  logo or catchphrases.
