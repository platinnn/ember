# Design

The strip is 30 points high and read at a glance, so everything on it follows a few rules.

**Shapes**
- A box is something you press. Every key is 26 points high with the corners of the Touch Bar's own keys, 6 points, and 8 points from the next. Things you only read have no box. Some of them can be tapped for more, and light up when touched.
- A key you press stays where it is, and its icon never moves. White means on. The key that opens something also closes it.
- What you slide along is a row of thin bars, and each bar is something real: five minutes on the chart, 2% on a slider. A slider's bars rise towards its handle, which carries the number and lies on top of them. Both sliders have the same keys in the same places; mute sits on the quiet side.
- A cut in a bar is real too: an hour on the 5-hour limit, a day on the weekly one. If a part would mean nothing, the bar is not cut.
- A small upright mark is one thing: a session, or a meeting.

**Colour.** Each has one job. The strip is black, and most of what is on it is white or grey.

| Colour | Means |
| --- | --- |
| Orange | Claude, and the tokens it uses |
| Blue | Claude is waiting for you |
| Green, amber, red | Will last; will run out early or is nearly gone; both |
| White | Yours to control |
| A calendar's own colour | That meeting |

**Type.** SF Rounded. 20 points for the one number that matters now, 13 for everything else, 10 for the hours under the chart. Two exceptions: Esc is 15, like Apple's, and a command waiting for your yes is in SF Mono, 12. Digits keep their width, so nothing jumps while counting.

**Motion.** Nothing animates under a moving finger. What you set off takes under 0.3 seconds, and leaves faster than it arrives. Things open from where you touched. A list follows the finger and comes to rest on an item. A finished session is rare enough to celebrate, for two seconds at most and always behind the text. With Reduce Motion on, everything lands at once.

**Sound.** One key sound, drawn for this and with no setting: the dial of a camera. Metal clicks, the part behind it seats four milliseconds later, and it is over before you notice. Letting go is the second half alone. Each ten on a slider is one notch you can count. The Sound settings of macOS turn it down or off.

**Surprises.** They cost nothing: no space, no changed setting, never in front of someone waiting for you, and over in seconds.

**Settings.** Grouped by what you are doing: Claude, Meetings, General. A setting sits right under the thing it needs, and says so while that is missing. Every row has an icon, a name, one line of explanation and one control. Only a missing connection gets a filled button.

The colours, shapes and timings are in `Sources/Drawing.swift`. Use those instead of new values.
