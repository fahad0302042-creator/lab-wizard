/// Where the app can be.
///
/// The original five tabs are all back (home, chemicals, apparatus, scanner,
/// reports) and the Aurora card-stack lives beside them as **Quick log**, so
/// nothing from the previous shell was lost.
enum HomeTab { home, chemicals, apparatus, quickLog, scanner, reports }

/// The words written along the bottom of the board, in [HomeTab] order.
///
/// Lowercase because Caveat is a joined script face and its capitals are formal
/// variants of the same letters — a board does not have ALL CAPS. And they are
/// whole words: the previous rail had to abbreviate to fit six segments across a
/// phone (`CHEMS`, `GEAR`) and then carry a separate map of spoken labels so a
/// screen reader could hear the real name. Writing the word out removes the
/// problem instead of compensating for it, which is the usual benefit of this
/// design and the usual cost of the old one.
///
/// `today` rather than `home`, because the first tab is the state of the shelf
/// and not a landing page.
const List<String> homeTabWords = <String>[
  'today',
  'chemicals',
  'apparatus',
  'log',
  'scan',
  'reports',
];
