/// Which of the three stock states an item is in.
///
/// It lives on its own because it is the one piece of the old theme that was
/// never about colour: the rule that decides whether someone reorders a reagent
/// in time is domain logic that happened to be declared in a palette file.
enum StockSignal { fine, order, empty }
