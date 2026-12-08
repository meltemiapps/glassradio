# Dependencies

Glass Radio uses no third-party code. Everything is Apple frameworks plus the five local packages in `Packages/`.

| Component | Source | Licence |
| --- | --- | --- |
| Station directory | Radio Browser API (`*.api.radio-browser.info`), queried at run time | Data in the public domain; service run by volunteers |
| Town list for Near Me | `App/Resources/Gazetteer/cities.tsv`, derived from GeoNames `cities15000` (populations of 20,000 or more; name, coordinates, country, first-level region) | CC BY 4.0, © GeoNames, credited in About |
| Build tools | XcodeGen (generation only, not shipped) | MIT |

The gazetteer can be rebuilt with the steps in `docs/ARCHITECTURE.md`.
