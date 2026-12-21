"""Turn a title into a URL slug."""
import re


def slugify(title):
    """Return a lowercase slug: letters and digits, joined by single dashes."""
    slug = title.lower()
    slug = re.sub(r"[^a-z0-9]+", "-", slug)
    return slug.strip("-")
