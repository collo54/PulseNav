/// The modes of the Tactile Keyboard screen. No Flutter imports.
///
/// [destination] is the Destination_Mode of incoming-message-reader
/// requirement 9, entered by a long press in [review]. [contactPage] is the
/// Contact_Page_Mode of requirement 12, entered from [destination].
enum KeyboardMode { compose, formatting, review, destination, contactPage }
