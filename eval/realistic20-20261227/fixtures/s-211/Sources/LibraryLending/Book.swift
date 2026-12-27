public struct Book: Equatable {
    public let isbn: String
    public let title: String

    public init(isbn: String, title: String) {
        self.isbn = isbn
        self.title = title
    }
}
