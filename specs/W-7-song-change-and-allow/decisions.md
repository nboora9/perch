# Decisions for Song change and Allow fixes (user answers, 2026-12-24)

1. Song change: the existing next/previous animation stays as it is for normal apps. The doubled cover happens only with YouTube Music in Brave; the fix covers any browser source and produces that same single animation. User: "i want the consistent next and previous song animation we have but this happens on youtube music on brave browser only"
2. Old cover fully leaves before the new one comes in: user chose "1 recommended". This conflicts with decision 1 if the normal animation overlaps; raised as the follow-up question in the spec (recommended: browsers copy the normal animation).
3. Allow: where Perch cannot answer, no dead button: the card says "Waiting for your OK in <app>" and its button takes you there. User: "allow has nothing to answer but rather take you there as recommended"; "2 recommended" (message plus Open, no pressing the agent's own button).
4. Failing case for Allow: Claude Code in VS Code. User: "3 with claude code in vs code"
5. Doubled cover reproduced in Brave while on YouTube Music. User: "4 brave while on youtube music"
