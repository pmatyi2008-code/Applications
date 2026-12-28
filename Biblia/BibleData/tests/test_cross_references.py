import sqlite3
import unittest
from pathlib import Path

APP = Path(__file__).resolve().parents[2] / "Biblia"


class CrossReferencesTest(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(f"file:{APP / 'crossReferences.db'}?mode=ro", uri=True)
        self.addCleanup(self.db.close)

    def address(self, edition, book, chapter, verse):
        return self.db.execute(
            "SELECT unit FROM address WHERE edition=? AND book=? AND chapter=? AND verse=?",
            (edition, book, chapter, str(verse)),
        ).fetchone()

    def test_every_mapped_address_exists_in_its_reader(self):
        for edition in ("KJV",):
            path = APP / "bible.sqlite"
            self.db.execute("ATTACH ? AS reader", (f"file:{path}?mode=ro",))
            self.assertEqual(self.db.execute("""
                SELECT COUNT(*) FROM address a LEFT JOIN reader.verses v
                ON v.translation_id=a.edition AND v.book_id=a.book
                AND v.chapter=a.chapter AND v.verse=a.verse
                WHERE a.edition=? AND v.id IS NULL
            """, (edition,)).fetchone()[0], 0)
            self.db.execute("DETACH reader")

    def test_john_3_16_links_to_romans_5_8_in_each_edition(self):
        for edition in ("KJV",):
            source, = self.address(edition, "John", 3, 16)
            target, = self.address(edition, "Rom", 5, 8)
            self.assertIsNotNone(self.db.execute(
                "SELECT 1 FROM link WHERE source=? AND start=? AND finish=?",
                (source, target, target),
            ).fetchone())


if __name__ == "__main__":
    unittest.main()
