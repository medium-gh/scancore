# Shows metadata

Shows can browse and search enabled video sources with no external catalogue credentials. Those sources own playback resolution. The app keeps source-specific title and episode identities and stores provider-supplied external IDs with the title. The existing Anime route and library media key remain stable.

## Optional catalogue

Use TMDB movie and TV searches as separate operations, with trending and discover lists, typed details, season episodes, external IDs and localized images. Key titles by kind and ID, such as `tmdb:movie:123` and `tmdb:tv:123`. Key TV episodes by the canonical episode ID when available, with season and episode numbers as matching inputs. Retain original and translated titles, nullable release dates and poster paths, and season zero. Exclude people from any combined search. Regional watch-provider data describes availability and has its own attribution requirements. [Search and details](https://developer.themoviedb.org/docs/search-and-query-for-details) · [Images](https://developer.themoviedb.org/docs/image-basics)

Keep catalogue matches as explicit links to existing provider records. Compare validated external IDs first, then normalized title, year and media kind. Ask the viewer to pick when candidates remain ambiguous. Preserve the choice independently of the principal title and episode identities so remakes, specials, split seasons and numbering corrections do not overwrite progress.

## Service and licensing

Resolve eligibility for SCANCORE Plus before distributing a shared TMDB integration. The developer API terms cover noncommercial use with attribution. Enable the integration after the project owner resolves licensing, and add an approved logo and the required notice in About or Credits. TVmaze covers series and episodes and requires CC BY-SA attribution and ShareAlike. A separate TVmaze integration would still leave a movie catalogue gap. [TMDB FAQ](https://developer.themoviedb.org/docs/faq) · [TVmaze API](https://www.tvmaze.com/api)

If a shared service is approved, use server-side credentials and allowlist its catalogue routes. Validate IDs, locale, region and page bounds. Key bounded caches by request type and those inputs. Coalesce identical requests, back off on HTTP 429, serve stale metadata where available, and keep local playback addresses and headers on the device. Verify missing credentials, HTTP 401 and 429, offline fallback, cancellation, and pagination with fixtures before enabling the service. [Rate limits](https://developer.themoviedb.org/docs/rate-limiting)
