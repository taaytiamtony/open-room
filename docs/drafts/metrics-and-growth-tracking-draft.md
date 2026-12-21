> **[DRAFT — FOR REVIEW ONLY / NO AUTOMATION CONFIGURED]**
> This document records baseline public metrics and proposes options for tracking growth.
> **No automated collection, workflows, tokens, or repository settings have been enabled.**

# Baseline Metrics & Growth Tracking Recommendations (Draft)

## 1. Baseline Snapshot (2026-12-21)

Source: public GitHub REST API for `https://github.com/taaytiamtony/open-room` (repo created `2026-12-16`, release `v1.0.0` published `2026-12-16`).

| Metric | Value | Notes |
|---|---|---|
| **Stars** | **2** | Public stargazers count |
| **Release Downloads (Total)** | **3** | `v1.0.0` asset `OpenRoom-1.0.0-macOS-Universal.dmg` |
| **Forks** | **0** | — |
| **Watchers (Subscribers)** | **0** | — |
| **Issues / Pull Requests** | **0 / 0** | None opened yet |
| **Other Package Channels** | **None** | Not listed in `homebrew-cask` or a separate tap |
| **Topics / Discussions / `.github`** | **Not set** | `topics: []`, Discussions disabled, no CI/templates |

> **Note on Traffic Metrics:** GitHub traffic endpoints (`/traffic/views`, `/traffic/clones`, `/traffic/popular/referrers`) require repository push/admin authentication and are retained by GitHub for **14 days only**.

---

## 2. Why Dedicated Tracking Matters

GitHub has two structural limitations for tracking growth:
1. **Traffic history expires after 14 days** (`views`, `clones`, `referrers`).
2. **Release `download_count` is cumulative only** — there is no built-in daily breakdown.

---

## 3. Recommended Tracking Options

### Level 1 — Lightweight Visibility (Zero Automation)

1. **README badges (Shields.io)** — optional addition to `README.md`:
   ```markdown
   ![GitHub Stars](https://img.shields.io/github/stars/taaytiamtony/open-room?style=flat)
   ![GitHub Downloads](https://img.shields.io/github/downloads/taaytiamtony/open-room/total?style=flat)
   ```
2. **Visual star growth chart:**
   - `https://star-history.com/#taaytiamtony/open-room&Date`
3. **Manual local snapshot (with authenticated GitHub CLI or API token):**
   ```bash
   gh api repos/taaytiamtony/open-room --jq '{stars: .stargazers_count, forks: .forks_count, issues: .open_issues_count}'
   gh api repos/taaytiamtony/open-room/releases --jq '[.[] | {tag: .tag_name, downloads: ([.assets[].download_count] | add // 0)}]'
   gh api repos/taaytiamtony/open-room/traffic/views --jq '{views_14d: .count, uniques_14d: .uniques}'
   gh api repos/taaytiamtony/open-room/traffic/clones --jq '{clones_14d: .count, uniques_14d: .uniques}'
   gh api repos/taaytiamtony/open-room/traffic/popular/referrers
   ```

### Level 2 — Optional Daily Snapshot Log (Future Setup, If Approved)

When ready to automate, run a daily scheduled job (e.g., in a dedicated private repo or separate `metrics` branch so `main` history stays clean) that appends one row per day to `metrics/daily.csv`:

```csv
date,stars,forks,dmg_downloads_total,dmg_downloads_delta,views_14d,unique_views_14d,clones_14d,unique_clones_14d,top_referrer
2026-12-21,2,0,3,0,0,0,0,0,none
```

Required endpoints for that future script:
- `GET /repos/taaytiamtony/open-room` (stars, forks, watchers, open issues)
- `GET /repos/taaytiamtony/open-room/releases` (per-asset and total `.dmg` downloads)
- `GET /repos/taaytiamtony/open-room/traffic/views`, `/traffic/clones`, `/traffic/popular/referrers` (requires a fine-grained PAT with `Administration: Read` on the repo, because the default `GITHUB_TOKEN` cannot read traffic endpoints)

---

## 4. Weekly Review Signals & Organic Growth Notes

- **README -> Download conversion:** `dmg_downloads_delta / unique_views` (measures how compelling the README, screenshot/demo, and install instructions are).
- **Download -> Star conversion:** `stars_delta / dmg_downloads_delta` (indicates real post-launch satisfaction and whether Gatekeeper friction hurts activation).
- **Top Referrers:** identify which communities (Reddit, Hacker News, Telegram, search) drive actual downloads rather than just views.
- **Repository Discoverability (manual settings, not changed by this draft):**
  - Adding GitHub **Topics** (e.g., `daw`, `macos`, `swiftui`, `cpp20`, `coreaudio`, `audio-dsp`, `music-production`, `fl-studio`, `synthesizer`, `open-source`).
  - Enabling **GitHub Discussions** for Q&A, show-and-tell, and feedback threads.
- **Future Distribution Note:** If Open Room is later distributed via a Homebrew Cask pointing to the GitHub Release `.dmg`, those downloads will automatically increment the GitHub Release `download_count`.
- **Privacy Recommendation:** Avoid hidden or opt-out telemetry inside the macOS app; open-source DAW users strongly prefer privacy-first software.
