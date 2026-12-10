<p align="center">
  <img src="https://raw.githubusercontent.com/jschm42/taleweaver/main/frontend/src/assets/svg/app-logo.svg" width="150" alt="TaleWeaver Logo">
  <br><em>Official Repository for TaleWeaver Adventure Blueprints.</em>
</p>

# TaleWeaver Adventures

Welcome to the official repository for **TaleWeaver** adventures! This collection contains curated adventure blueprints, settings, and storylines designed to be played with the [TaleWeaver Engine](https://github.com/jschm42/taleweaver).

TaleWeaver is a generative AI roleplaying engine that uses Large Language Models and cinematic Text-to-Speech to create immersive, dynamic narratives. This repository serves as the central library for sharing and preserving these created worlds.

## 🚀 Playing Adventures

**In TaleWeaver (Recommended):** Open the adventure library in the TaleWeaver portal and install any adventure directly. The app reads `library.json` and downloads the adventure's files straight from this repository.

**Manual Import (`.adz`):** To package an unpacked adventure directory into a `.adz` archive and import it via **Import Adventure** in TaleWeaver:

```bash
# Linux / macOS
cd kitchen-crisis && zip -r ../kitchen-crisis.adz adventure.adv assets
```

```powershell
# Cross-platform (Python 3.10+, e.g. Windows PowerShell)
cd kitchen-crisis
python -m zipfile -c ../kitchen-crisis.adz adventure.adv assets
```

## 🤝 Submitting Your Own Adventure (Pull Request)

Community contributions are welcome! Because TaleWeaver reads adventures directly from the unpacked directories and `library.json`, please follow the workflow below so your adventure integrates cleanly.

### Prerequisites & Preparation

* **Tools:** [Git](https://git-scm.com/), **Python 3.10+** (standard library only — no extra packages required), and a GitHub account.
* **Metadata check:** Before exporting your adventure from TaleWeaver as a `.adz` file, verify that the adventure metadata is complete:
  * **Title** and **Teaser**
  * **Version** (e.g. `1.0.0`)
  * **Author / Creator**
  * **Language** (e.g. `English`, `German`)
  * **License** (compatible with [CC BY-NC 4.0](LICENSE))
  * **Cover image**
  * **Age rating & content policy:** Mandatory `age_rating` (`0`, `6`, or `12` — strictly **12+ / PG-13 maximum**) and accurate `content_warnings`. Adventures that are unrated, rated `16` / `18`, or violate [CONTENT_POLICY.md](CONTENT_POLICY.md) are rejected automatically by `scripts/add_adventure.py` and the PR CI check.
* **Rights:** Only submit adventures and assets you created yourself or have permission to share under the repository license.

### Step-by-Step PR Workflow

> **Quick option (helper script):** Once you have cloned your fork, you can automate branch creation, unpacking, committing, pushing, and opening a PR in one command:
>
> ```bash
> # Linux / macOS
> ./scripts/update-library.sh --pr path/to/my-adventure.adz
> ```
>
> ```powershell
> # Windows PowerShell
> .\scripts\update-library.ps1 -Pr path\to\my-adventure.adz
> ```
>
> Or follow each step manually below:

1. **Fork & clone the repository**
   * Click **Fork** on [jschm42/taleweaver-adventures](https://github.com/jschm42/taleweaver-adventures) to create your own copy on GitHub (or sync your existing fork's `main` branch first).
   * Clone your fork locally:

     ```bash
     git clone https://github.com/<your-username>/taleweaver-adventures.git
     cd taleweaver-adventures
     ```

2. **Create a new branch**

   ```bash
   git checkout -b add-my-adventure
   ```

3. **Unpack the `.adz` and update `library.json`**

   ```bash
   # Linux / macOS
   python3 scripts/add_adventure.py path/to/my-adventure.adz

   # Windows
   python scripts/add_adventure.py path\to\my-adventure.adz
   ```

   What `scripts/add_adventure.py` does automatically:
   * Unpacks `adventure.adv` and `assets/` into `<slug>/` (derived from the title in `lowercase-kebab-case`; override for a new adventure with `--slug my-custom-slug`).
   * Generates a starter `<slug>/README.md` (or keeps your existing one on updates), which you can optionally expand with a short player-facing summary.
   * Shortens overlong asset filenames (over 80 characters) and updates their references in `adventure.adv` so checkouts and imports work on Windows (260-character path limit).
   * Regenerates `library.json` from all adventure directories.

   > **Note:** `.adz` files are listed in `.gitignore` and must **not** be committed to the repository.

4. **Review your changes**

   ```bash
   git status
   git diff library.json
   ```

   Confirm that only your `<slug>/` folder and `library.json` are modified or added.

5. **Commit and push to your fork**

   ```bash
   git add <slug> library.json
   git commit -m "Add <Adventure Title> (v1.0.0)"
   git push -u origin add-my-adventure
   ```

6. **Open a Pull Request**
   * Go to your fork on GitHub and click **Compare & pull request** targeting the `main` branch of `jschm42/taleweaver-adventures`.
   * Include a short description in the PR: adventure title, version, language, a brief premise, and whether it is a new adventure or an update.

### Resolving `library.json` Merge Conflicts

Never edit or resolve `library.json` conflicts by hand. If `main` moved forward while your PR was open:

```bash
git fetch origin
git rebase origin/main   # or merge main into your branch
python3 scripts/add_adventure.py --rebuild
git add library.json
```

## 🔄 Updating an Existing Adventure

1. Update the adventure in TaleWeaver, bump its **version**, and export a new `.adz`.
2. Unpack the new `.adz` (you can pass one or multiple `.adz` files at once):
   * Using the helper script (pulls fast-forward first, unpacks, and shows a scoped diff; add `--commit` / `-Commit` and `--push` / `-Push` to commit and push directly):

     ```bash
     # Linux / macOS
     ./scripts/update-library.sh path/to/adventure.adz
     ./scripts/update-library.sh --commit --push *.adz
     ```

     ```powershell
     # Windows PowerShell
     .\scripts\update-library.ps1 path\to\adventure.adz
     .\scripts\update-library.ps1 -Commit -Push *.adz
     ```

   * Or directly with Python: `python3 scripts/add_adventure.py path/to/adventure.adz` (or `python ...` on Windows).
   * The script matches the existing directory by `adventure.origin_id`, so even a retitled adventure keeps its slug.
   * The target directory is replaced cleanly (removed assets disappear automatically), while `<slug>/README.md` is preserved.
3. If you edited files inside `<slug>/` manually instead of importing a `.adz`, regenerate or verify the index with:

   ```bash
   python3 scripts/add_adventure.py --rebuild
   python3 scripts/add_adventure.py --check
   ```

4. **Contributors:** Follow the PR workflow above (`--pr` / `-Pr` or `git add <slug> library.json`, commit, push, open PR).
   **Maintainers:** Review the diff, commit, and push to `main` — that is the release; there is no separate build step.

## 📂 Repository Layout

Every adventure lives unpacked in its own directory at the repository root:

```
<slug>/                     one directory per adventure
  adventure.adv             blueprint (JSON)
  assets/                   scene images, portraits, cover art, audio
  README.md                 short summary
CONTENT_POLICY.md           PG-13 (12+ maximum) repository content policy
library.json                index the TaleWeaver app reads (generated, do not edit)
scripts/add_adventure.py    unpacks .adz bundle(s), validates, and rebuilds library.json
scripts/update-library.sh   Bash helper for updating, committing, pushing, and PRs
scripts/update-library.ps1  PowerShell helper for Windows (5.1+) and PowerShell 7+
```

The authoritative identity of an adventure is `adventure.origin_id` inside `adventure.adv`; it becomes the `id` field in `library.json`.

## 🛠️ Adventure Formats

* **`.adv` (JSON):** The core blueprint of an adventure. It contains the world manifesto, scene definitions, NPC data, scripts, and RPG mechanics.
* **`.adz` (ZIP):** An "Adventure Zip" package containing `adventure.adv` at the archive root plus an `assets/` folder with scene images, character portraits, and audio.

## 🎨 Credits & Image Generation

The visual immersion in these adventures is made possible by state-of-the-art AI generation.

* **Images:** Most scene and character illustrations in the adventures are generated using **FLUX.1 [schnell]** and **FLUX.2 [klein]** models by **[Black Forest Labs](https://blackforestlabs.ai/)**.
* **Engine:** All adventure logic and narrative structure are powered by the **TaleWeaver** omniscient AI Gamemaster.

## ⚖️ License & AI Content

* **Repository License:** All files in this repository (adventure blueprints, documentation, and assets) are licensed under the [Creative Commons Attribution-NonCommercial 4.0 International License (CC BY-NC 4.0)](LICENSE). You are free to share and adapt the material for non-commercial purposes, provided that appropriate credit is given. See the [LICENSE](LICENSE) file for the full legal text.
* **AI-Generated Content:** Content produced by AI models (text and images) is subject to the terms of the respective providers. Images generated with Black Forest Labs' FLUX models are typically available for use under their specific open or commercial licenses, but the surrounding adventure material in this repository remains under CC BY-NC 4.0.

---
*Weave your own stories. Explore the infinite.*
