# Board

The family's day at a glance, sized to be read from across a kitchen. It is laid out in the order a family asks.

1. **The date**, in `display`, with the time and the week's name under it.
2. **On now and Next.** Two panels: what has started and not ended, and what starts next today with how long until it does ("Next, in 25 minutes"). Titles are `title-2`. They sit side by side where each fits on one line, and one above the other where not.
3. **Clashes**, in words, when there are any.
4. **Today**, then **Tomorrow**: one list each for the whole family in time order, all-day events first. A row is the time in tabular figures, the person's disc, then the title in `title-3` with the person's name, "On now", a clash and a leave-by time under it. Untagged calendars are "Everyone".
5. **Meals**: today's dishes and who each is for.
6. **People**: one panel each, in the family's order, then Everyone. The name in `title-2`, their stars, what they do next, up to four open reminders, and the button that shares their day.

On an iPad or a Mac with room (760px or more), the day is the wide column on the left, with Meals and People in a narrower column beside it. On an iPhone, and at the accessibility text sizes, everything is one column in the order above. At those sizes the time goes above its title and the discs are left out, so no word is split.

Each panel is `plaster-raised` with `radius-md` and `space-4` padding. Section headings (`title-2`) sit on the page above their panel, as a grouped list's do. Rows in a list are separated by a hairline.

- The only button is the one that shares a person's day. The Board is for reading; changes and ticking happen on Today and To do.
- On iPad the Board can keep the screen on. Then burn-in matters: keep the panels on `plaster`, never on a tile fill.

What goes where is worked out by `BoardDay` in `InglenookCore`: plain code, no brain.
