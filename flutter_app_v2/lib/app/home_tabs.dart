/// Where the app can be.
///
/// Six tabs. **history** is where the deleted Quick log card-stack left its other
/// half: the card deck was a way to record, and recording now happens on the item
/// itself, but the ordered list of what happened existed nowhere else in the app.
/// The events are the user's data, so the tab stayed and became that list.
enum HomeTab { home, chemicals, apparatus, history, scanner, reports }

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
