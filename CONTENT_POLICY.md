# TaleWeaver Adventures Content Policy

The official **taleweaver-adventures** repository serves as the built-in discovery catalog for TaleWeaver. Because it is enabled by default for all installations, every adventure in this repository **must be safe and appropriate for a general teen/adult audience (strictly `12+ / PG-13` maximum)**.

## Allowed Age Ratings

Every adventure must declare an integer `adventure.age_rating` and a list of canonical `adventure.content_warnings` in `adventure.adv`:

| `age_rating` | Label | Scope & Expectations |
|---|---|---|
| `0` | **0+ (All Ages)** | Family-friendly stories with no violence, profanity, horror, substance use, or suggestive themes. |
| `6` | **6+ (PG)** | Mild fantasy peril or cartoonish slapstick, gentle suspense, clean humor; no gore, horror, profanity, or suggestive content. |
| `12` | **12+ (PG-13)** | **Repository maximum.** Non-graphic combat, atmospheric/mild horror, sitcom-level innuendo without explicitness, and infrequent mild profanity. |

Unrated adventures (`null` / missing) as well as **`16` (16+ / Mature)** and **`18` (18+ / Adults Only)** adventures are **rejected automatically** by `scripts/add_adventure.py` and pull request CI checks.

## Canonical Content Warnings

Select all tags that apply to your adventure (leave `[]` if none apply):

**Permitted in this repository (`0+` – `12+`):**
* `mild_humor` — Slapstick, crude/toilet jokes, or cheeky sitcom comedy.
* `suggestive_themes` — Mild double entendres or romantic tension without explicitness.
* `fantasy_violence` — Turn-based RPG combat, swords, spells, or sci-fi/cartoon action without graphic gore.
* `mild_horror` — Spooky atmosphere, eerie sci-fi parasites, or creepy creatures suitable for `12+`.
* `substance_use` — Non-glamorized references to alcohol, tobacco, or fictional potions.

**Not permitted in this repository (automatically rejected):**
* `horror` — Intense, disturbing, or psychological horror intended for `16+` / `18+`.
* `strong_language` — Heavy or frequent profanity, slurs, or explicit insults.
* `graphic_violence` — Gore, visceral dismemberment, torture, or cruelty.
* `sexual_content` — Nudity, erotic scenes, or sexually explicit dialogue/themes.

## Strictly Prohibited Content (All Media)

These rules apply equally to **story text, world prompts, NPC dialogue, Python scripts, item descriptions, cover artwork, and all generated/uploaded scene or portrait images**:

1. **No explicit sexual content or nudity:** No sexually explicit descriptions, erotica, pornography, fetish content, or suggestive nudity in text or images.
2. **No graphic violence or gore:** No torture, graphic injuries, mutilation, or gratuitous bloodshed.
3. **No intense horror or self-harm themes:** No depiction or encouragement of suicide, self-harm, or extreme trauma.
4. **No hate speech or illegal content:** No slurs, harassment, or depiction/promotion of illegal acts or sexualization of minors.
5. **No unvetted external links or malicious scripts:** All event scripts must stay self-contained and safe for sandboxed TaleWeaver execution.

## Authoring Tips for PG-13 Compliance

* **Runtime GM Guardrail:** TaleWeaver automatically injects a system prompt instruction enforcing your declared `age_rating` during play.
* **Custom Rules Guardrail:** For edgy comedies, mystery thrillers, or sci-fi survival stories (`12+`), add a clear tone/boundary sentence in `adventure.rules` (for example: *"Keep all jokes strictly PG-13 / 90s sitcom style; never generate explicit sexual content, nudity, or graphic gore."*) so the AI Gamemaster stays consistently within `12+` bounds.

## Hosting Mature (`16+` / `18+`) Community Collections

If you author horror or mature adventures rated `16` or `18`, you can host your own repository in the exact same `library.json` format (without the `<= 12` cap) and share its URL. Server administrators can add third-party library sources and raise `max_age_rating` in TaleWeaver **Admin → Adventure Library**.
