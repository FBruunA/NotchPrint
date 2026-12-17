# Bass — "Cut Paper"

**1. Philosophy.** One idea, one gesture. The notch is a black paper cut-out; a single flat-colour line is drawn around its silhouette, the way a Bass title bar sweeps the frame. How far the line has travelled IS the progress. Numerals sit in black "tabs" attached to the notch, never on top of the line.

**2. History.** (a) Saul Bass's Vertigo/Anatomy of a Murder titles: one shape, kinetic, told in a gesture. (b) The AT&T globe / United tulip: reduced geometry read at any size. (c) Film leader countdown strips and the Braun/Rams-era analogue progress bars: segmented, quartile cuts.

**3. Future.** The notch grows tabs only when it has something to say: the silhouette itself is the status. Idle is a bare dotted outline plus one hollow ring; the shape of the notch changes with state (nobody ships a morphing hardware-notch extension as the status).

**4. Motion.** Collapsed: nothing moves while idle/paused/complete/offline. Printing: one white comet sweeps the printed portion every 6 s (smoothstep, 1.6 pt stroke; a CAShapeLayer strokeEnd/strokeStart animation, no per-frame work). Error: glyph opacity breathes 2.4 s. Expand/collapse: 0.35 s ease-out, island grows from the notch silhouette. Reduce Motion removes comet and breathing. Never animates: progress line (steps on updates), text.

**5. Weaknesses.** Tabs cover about 90 pt of menu bar items while active. The line hangs 4 pt below the menu bar. Right tab is tight for "100%" and long words. Dotted idle outline is faint on light wallpapers.

**6. Why it wins.** Progress is a shape you see before you read, with segment cuts and a head marker, calm as a paper cut and unmistakable across all eight states, in black, colour and light.
