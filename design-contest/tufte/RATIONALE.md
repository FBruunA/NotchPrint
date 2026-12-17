# Tufte: the notch as an instrument

1. **Philosophy.** Maximum data-ink, minimum chrome. The notch's own silhouette becomes the axis of a progress chart; nothing is drawn that does not carry data. Words and glyphs always accompany colour.

2. **History.** Minard's Napoleon map (one line, width = quantity, time and place in a single stroke); Tufte's sparklines ("word-sized graphics" with an end-point value); Marey's chronophotography and railway timetables (the process laid out along one axis).

3. **Future.** Layer-barcode memory: the 90 layer bars double as a scrub axis. Hover a bar and the camera shows the archived frame for that layer, so progress becomes a navigable time series, not a number.

4. **Motion.** Collapsed: a hairline trace along the notch edge (left to right under the notch, 25/50/75 tick gaps); one glint travels the filled part every 7 s, with the head halo breathing at 4 s. Both are Core Animation opacity or position loops, printing only. Idle, paused, complete, error and offline are static. Expanded: 0.25 s ease-out grow (not rendered in stills). Reduce Motion removes glint and halo.

5. **Weaknesses.** The 1.8 pt trace is very fine; the satellite pill covers about 70 pt of the menu bar; the layer barcode is dense; sparklines are small and bed history is approximated.

6. **Why it wins.** It answers "how far along?" the way a good chart does: by position along a line, readable in a glance with no number needed, and richer detail follows on hover.
