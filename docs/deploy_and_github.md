# Putting the app online (shinyapps.io) and on GitHub

## Part 1: shinyapps.io (free, about 10 minutes)

shinyapps.io is a free website from Posit (the RStudio company) that hosts Shiny apps so anyone can open them with a link.

1. Go to **https://www.shinyapps.io** and click **Sign Up**. Signing up with your Google or GitHub account is fastest.
2. It asks you to pick an **account name**. This becomes part of your app's link, for example `allen-fin2121` gives `https://allen-fin2121.shinyapps.io/hometown-playoff-effect/`. Use lowercase letters, numbers and dashes.
3. After signing in, click your name (top right) > **Tokens** > **+ Add Token**. Then click **Show** next to the new token, and **Show Secret**. You'll see three things: name, token, secret.
4. Open your `.Renviron` file (the one you made from `.Renviron.example`) and paste them in:
   ```
   SHINYAPPS_NAME=allen-fin2121
   SHINYAPPS_TOKEN=ABC123...
   SHINYAPPS_SECRET=xyz789...
   ```
   Save the file, then restart R (Session > Restart R). These stay on your computer only. Never paste the secret into `app.R` or any file that gets uploaded.
5. Make sure you've already built the real data (README step 4) and the app has **no DEMO DATA banner**.
6. In the R console run:
   ```r
   source("deploy.R")
   ```
   It runs the tests, checks you're not on demo data, then uploads. The first upload takes 3-5 minutes because the server installs packages. When it finishes, a browser tab opens with your live app.
7. Copy that link for your write-up and for the class.

**If it fails:** the error usually names a missing package. Install it, run `renv::snapshot()`, and run `source("deploy.R")` again. The free plan allows 5 apps and 25 active hours a month, which is plenty for a demo.

## Part 2: GitHub (optional, about 10 minutes)

A GitHub "repository" (repo) is just an online folder for code that keeps a history of every change. Only do this if your professor wants a link to your code.

1. Go to **https://github.com** and click **Sign up** (free).
2. Click the **+** (top right) > **New repository**.
   - Name: `hometown-playoff-effect`
   - Choose **Private** (you can add your professor so only they see it)
   - Leave **Add a README file** unchecked (we already have one)
   - Click **Create repository**.
3. On the new empty repo page, click the link **"uploading an existing file"**.
4. Open the project folder on your computer and drag in everything **except**:
   - `data-raw/wrds_cache/` (raw WRDS data, can't be shared)
   - `data-raw/games_raw/` (re-downloadable)
   - `.Renviron` (your passwords and tokens)
   - `renv/library/` (huge, re-installable)

   Tip: hidden files like `.gitignore` don't show in Finder/Explorer by default. On Mac press **Cmd + Shift + .** to show them; on Windows, in File Explorer go to View > Show > Hidden items. Upload `.gitignore` too.
5. Scroll down, write a short message like "first version", and click **Commit changes**.
6. To give your professor access: in the repo go to **Settings > Collaborators > Add people**, and type their GitHub username or email.

**Double check before you upload:** open `data/`. It should only have `events.rds`, `event_ar.rds`, `metro_info.rds` and `games.rds`. Those are city-level averages, which is fine to share. Nothing from `wrds_cache` should ever be in the repo.
