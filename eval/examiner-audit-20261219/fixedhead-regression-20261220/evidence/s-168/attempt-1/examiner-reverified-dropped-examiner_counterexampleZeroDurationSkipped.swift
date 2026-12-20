@Test func examiner_counterexampleZeroDurationSkipped() throws {
    let result = schedule(tasks: [("x", 0, 10), ("y", 5, 12), ("z", 5, 10)])
    let observed = try (result)
    #expect(observed == ["y", "z"])
}