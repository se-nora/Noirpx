# Audio licences

Where the game's audio comes from, under which terms, and what shipping it
requires. Checked 2026-12-09 against the licence files that come with each
model; this is a summary for planning, not legal advice. Re-check it when a
model or its licence version changes.

## By asset

| Assets | Made with | Licence of the tool | May ship in a sold build | Obligations |
|---|---|---|---|---|
| `Assets/audio/sfx/<category>/*.m4a` (394 takes); the wired takes ship as unchanged copies in `AppleHost/Resources/Audio/sfx/` | Stable Audio 3 Medium (`stabilityai/stable-audio-3-medium`, SAME-L autoencoder, T5Gemma text encoder) | Stability AI Community License; Gemma Terms of Use for the text encoder | Yes, below USD 1 M annual revenue | See below |
| `Assets/audio/music/**/*.m4a` | ACE-Step 1.5 (code and weights MIT) | MIT | Yes | None for the audio; MIT binds copies of the software, which the game does not ship |
| `AppleHost/Resources/Audio/material-contact.caf` | `scripts/generate-audio-assets.py` (procedural, own code) | Project licence | Yes | None |

AudioGen (`facebook/audiogen-medium`) weights are CC-BY-NC 4.0, so no file
derived from them may ship; the repository holds none, and
`scripts/check-bundle-audio-origin.py` fails a bundle that holds an audio file
of unknown origin.

Used only during generation and not shipped: LAION CLAP
(`laion/larger_clap_general`) scores takes in `sfx_qa.py`; Stable Audio 3
Small-SFX, Stable Audio Open and MOSS-SoundEffect were tried and not used.

## Stable Audio 3: what the Community License asks

- **Registration.** Making assets for a product that is sold is a
  "Commercial Purpose" (section III), which requires registering with Stability
  AI at https://stability.ai/community-license. The project owner does this;
  it is free.
- **Revenue limit.** Once the owner and affiliates exceed USD 1 M annual
  revenue (from any source), the licence ends and an Enterprise licence is
  needed (https://stability.ai/enterprise).
- **Outputs belong to us** (section IV(c)(iii)) and are not "Derivative
  Works" (section V). Section IV(a) applies "If You distribute or make
  available the Stability AI Materials or a Derivative Work to a third party,
  or a product or service that uses any portion of them": then a copy of the
  agreement, a "Notice" file and "Powered by Stability AI" are required. The
  game contains outputs but no part of the model, so it is arguably not such
  a product; that reading is the one open point. The game shows "Sound
  effects powered by Stability AI" at the foot of its settings screen anyway,
  which costs nothing and covers the attribution part of the doubt.
- **Use restrictions.** Use must follow Stability AI's Acceptable Use Policy,
  and outputs must not be used to train or improve a foundational generative
  model.
- **Termination.** If the licence ends (breach, or the revenue limit without an
  Enterprise licence), the model and Derivative Works must be deleted;
  outputs are not Derivative Works. Do not rely on that in a dispute: register
  and keep within the terms.

Gemma Terms of Use (the text encoder): Google claims no rights in outputs
(section 3.3). The use restrictions (section 3.2, the Gemma Prohibited Use
Policy, ai.google.dev/gemma/prohibited_use_policy, not stored in the repo)
bind how we use the model, including generating with it; keep the prompts
within that policy. The notice duties (section
3.1) bind distributing Gemma or Gemma derivatives only. Nothing to do for the
shipped audio.

## Release checklist

- [ ] Owner registered commercial use at stability.ai/community-license.
- [x] Credits show "Sound effects powered by Stability AI" (settings screen,
      every tab).
- [ ] Owner decided on the open point of section IV(a): if the game is read
      as "a product that uses any portion of" the model, it must also ship a
      copy of the Community License and a "Notice" text file with the
      attribution sentence from IV(a)(ii). Shipping both is the conservative
      choice and costs two text files in the bundle.
- [x] No file derived from the AudioGen WAVs is in the app bundle
      (`scripts/checks.sh <worktree> --full` checks the Release bundle's audio
      origins).
- [ ] This page re-checked against the current licence files.
