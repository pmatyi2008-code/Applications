PRAGMA foreign_keys=ON;
PRAGMA user_version=1;
CREATE TABLE translations(id TEXT PRIMARY KEY NOT NULL);
CREATE TABLE books(book_id TEXT PRIMARY KEY NOT NULL);
CREATE TABLE verses(
 id INTEGER PRIMARY KEY, translation_id TEXT NOT NULL REFERENCES translations,
 book_id TEXT NOT NULL REFERENCES books, book_name TEXT NOT NULL,
 chapter INTEGER NOT NULL CHECK(chapter>0), verse TEXT NOT NULL,
 text TEXT NOT NULL CHECK(length(text)>0), position INTEGER NOT NULL CHECK(position>0),
 UNIQUE(translation_id, book_id, chapter, verse), UNIQUE(translation_id,position)
);
-- A common reference system chosen for the project. Verse labels may include suffixes.
CREATE TABLE reference_units(
 id INTEGER PRIMARY KEY, book_id TEXT NOT NULL REFERENCES books,
 chapter INTEGER NOT NULL CHECK(chapter>0), verse TEXT NOT NULL,
 UNIQUE(book_id, chapter, verse)
);
CREATE TABLE verse_mapping(
 verse_id INTEGER NOT NULL REFERENCES verses, reference_id INTEGER NOT NULL REFERENCES reference_units,
 source TEXT NOT NULL, PRIMARY KEY(verse_id,reference_id)
);
CREATE INDEX mapping_by_reference ON verse_mapping(reference_id);
CREATE TABLE lexemes(
 id INTEGER PRIMARY KEY, language TEXT NOT NULL, lemma TEXT NOT NULL,
 strong TEXT, transliteration TEXT, meaning_hu TEXT, meaning_en TEXT
);
CREATE INDEX lexeme_by_strong ON lexemes(strong);
-- Both original-language editions and translations have ordered tokens.
CREATE TABLE tokens(
 id INTEGER PRIMARY KEY, verse_id INTEGER NOT NULL REFERENCES verses,
 position INTEGER NOT NULL CHECK(position>0), surface TEXT NOT NULL,
 lexeme_id INTEGER REFERENCES lexemes, morphology TEXT, UNIQUE(verse_id,position)
);
CREATE INDEX occurrences ON tokens(lexeme_id);
CREATE TABLE word_alignment(
 original_token INTEGER NOT NULL REFERENCES tokens, translated_token INTEGER NOT NULL REFERENCES tokens,
 source TEXT NOT NULL, PRIMARY KEY(original_token, translated_token)
);
