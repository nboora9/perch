# Share kit

Builds the folder we hand to testers: installer, readme, slides, video and help pages.
Everything is made from real captures of the running app (Debug build's test channel).

| Piece | Made by | Output |
|---|---|---|
| Installer | `scripts/make-installer.sh <folder>` | `Install Perch.pkg` |
| Help wiki | `python3 build_help.py <folder>/Help` (images in `<folder>/Help/images`) | 15 articles, search |
| Slides | `node deck.js <images> "<folder>/Perch Guide.pptx"` (needs `pptxgenjs` and a `dims.json` of image sizes beside it) | 17 slides |
| Video | `say` narration per scene, then `makevideo scenes.json "<folder>/Perch Tour.mp4"` | ~2 min, narrated |
| Readme | `Start Here.html`; `web pdf` renders `Read Me First.pdf` | |
| Captures | `trim` crops island captures; `topcrop` crops Settings panes | |

`web`, `trim`, `topcrop` and `makevideo` are small Swift tools: `swiftc -O <file>.swift -o <name>`.

When features change, re-capture, rebuild, and bump the beta number in `build_help.py`,
`deck.js` and `Start Here.html`.
