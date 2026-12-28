import Foundation

enum DailyPassage {
    static func on(_ date: Date) -> (String, String) {
        let ordinal = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 1
        return verses[ordinal % verses.count]
    }
    private static let verses = [
        ("Philippians 4:4", "Rejoice in the Lord alway: and again I say, Rejoice."),
        ("1 Thessalonians 5:17", "Pray without ceasing."),
        ("John 10:11", "I am the good shepherd: the good shepherd giveth his life for the sheep."),
        ("Matthew 5:9", "Blessed are the peacemakers: for they shall be called the children of God."),
        ("Psalms 119:105", "Thy word is a lamp unto my feet, and a light unto my path."),
        ("1 John 4:19", "We love him, because he first loved us."),
        ("Romans 12:21", "Be not overcome of evil, but overcome evil with good."),
        ("Psalms 100:2", "Serve the LORD with gladness: come before his presence with singing."),
        ("1 Corinthians 16:14", "Let all your things be done with charity."),
        ("Psalms 34:8", "O taste and see that the LORD is good: blessed is the man that trusteth in him."),
        ("Proverbs 3:5", "Trust in the LORD with all thine heart; and lean not unto thine own understanding."),
        ("Matthew 5:8", "Blessed are the pure in heart: for they shall see God."),
        ("Hebrews 13:8", "Jesus Christ the same yesterday, and to day, and for ever."),
        ("John 14:6", "Jesus saith unto him, I am the way, the truth, and the life: no man cometh unto the Father, but by me.")
    ]
}
