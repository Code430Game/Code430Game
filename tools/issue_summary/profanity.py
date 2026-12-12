"""A word list for what the AI writes on an issue: the model is told not to swear, and this
masks whatever slips through (a swear echoed from the player's words, say). The player's own
words are never changed, only folded away on the issue.

Masking keeps the first letter: "shit" becomes "s***". Whole words only, any case, with the
common endings, so "class" or "Scunthorpe" are left alone.
"""

from __future__ import annotations

import re

# Stems; each also matches with the endings below. Kept short and common: this is a safety net
# behind the instructions, not a content filter.
STEMS = [
    "fuck", "fck", "fuk", "shit", "shite", "bullshit", "piss", "cunt", "bitch", "bastard",
    "asshole", "arsehole", "dick", "dickhead", "cock", "prick", "twat", "wanker", "bollocks",
    "motherfuck", "goddamn", "damn", "crap", "slut", "whore", "fag", "faggot", "retard",
    "nigger", "nigga", "spic", "kike", "chink", "tranny",
]  # fmt: skip
_ENDINGS = r"(?:s|es|ed|er|ers|ing|in|y|ty|tard|face|head|hole|wit)?"
# A stem may double its last letter before an ending ("shitting", "bullshitting").
_STEM = "|".join(
    re.escape(w) + "(?:" + re.escape(w[-1]) + ")?" for w in sorted(STEMS, key=len, reverse=True)
)
_WORDS = re.compile(r"\b(?:" + _STEM + r")" + _ENDINGS + r"\b", re.IGNORECASE)


def mask(text: str) -> str:
    """`text` with every listed word masked to its first letter and asterisks."""
    return _WORDS.sub(lambda m: m.group(0)[0] + "*" * (len(m.group(0)) - 1), text)


def has_swearing(text: str) -> bool:
    return bool(_WORDS.search(text))
