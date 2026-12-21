import unittest

from slugify import slugify


class SlugifyTest(unittest.TestCase):
    def test_plain_title(self):
        self.assertEqual(slugify("Hello World"), "hello-world")

    def test_punctuation(self):
        self.assertEqual(slugify("  Git, hooks & refs!  "), "git-hooks-refs")

    def test_accents(self):
        self.assertEqual(slugify("Café Olé"), "cafe-ole")


if __name__ == "__main__":
    unittest.main()
