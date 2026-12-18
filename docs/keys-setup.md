# Keys for 3.5.0

Three keys turn on new 3.5.0 features. Add each one as a **repository secret** on GitHub: medium-gh/scancore → Settings → Secrets and variables → Actions → New repository secret. Use the exact names below. The builds read them from there, so the keys never go into the code.

## 1. TMDB: Shows and Movies

Without this key, the Shows section, TV/movie search, show pages, the TV schedule and trending rows stay hidden.

1. Sign in at https://www.themoviedb.org and open https://www.themoviedb.org/settings/api.
2. Request an API key. Pick "Developer", accept the terms, and fill in the form. The app is SCANCORE, a free, open-source reader and player; use the GitHub page as the URL.
3. Copy the **API Key** (the short one, not the long "Read Access Token").
4. Add the secret **`SCANCORE_TMDB_API_KEY`** = that key.

## 2. Simkl: TV and movie tracking

Without this, Simkl stays hidden in Connections.

1. Sign in at https://simkl.com and open https://simkl.com/settings/developer/new/.
2. Name it SCANCORE. For the redirect URI, enter `urn:ietf:wg:oauth:2.0:oob` (SCANCORE signs in with a PIN code).
3. Copy the **Client ID**. The secret is not needed.
4. Add the secret **`SCANCORE_SIMKL_CLIENT_ID`** = that Client ID.

## 3. MangaBaka: sign in through the browser (optional)

Without this, MangaBaka still works, but each user pastes a token. With it, users press Connect and allow SCANCORE on MangaBaka's page, like Mihon.

1. Sign in at https://mangabaka.org and open https://mangabaka.org/my/apps/new.
2. Name it SCANCORE. Type: **Native app**, client: **Public** (PKCE, no secret).
3. Redirect URI: `http://127.0.0.1:52817/mangabaka` (exactly).
4. Scopes: openid, profile, library.read, library.write, offline_access.
5. Copy the **Client ID** and add the secret **`SCANCORE_MANGABAKA_CLIENT_ID`** = that Client ID.

## Nothing needed for

- **IntroDB** (skip intros in shows and films): reading needs no key.
- **AniList, MyAnimeList, Comick**: already set.

## Local builds (optional)

To test them on your PC, set the same names as environment variables before configuring a fresh build folder:

```powershell
$env:SCANCORE_TMDB_API_KEY = "..."
$env:SCANCORE_SIMKL_CLIENT_ID = "..."
$env:SCANCORE_MANGABAKA_CLIENT_ID = "..."
```

## Flathub

Flathub builds can't read GitHub secrets, so the Flatpak ships without TMDB, Simkl and MangaBaka browser sign-in unless the keys go into the Flatpak manifest's build options (which makes them public).
