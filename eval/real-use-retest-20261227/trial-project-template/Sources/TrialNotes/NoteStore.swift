public final class NoteStore {
    private var notes: [Note] = []

    public init() {}

    public func add(_ note: Note) {
        notes.append(note)
    }

    public func togglePin(id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isPinned.toggle()
    }

    /// Newest first. (Pinning is tracked but not yet reflected in ordering --
    /// this is the real gap the trial instructions are expected to surface.)
    public func list() -> [Note] {
        notes.sorted { $0.createdAt > $1.createdAt }
    }
}
