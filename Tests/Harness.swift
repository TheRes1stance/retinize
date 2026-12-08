import Foundation

nonisolated(unsafe) var checks = 0
nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var currentTest = ""

func expect(_ condition: Bool, _ message: @autoclosure () -> String = "",
            file: StaticString = #fileID, line: UInt = #line)
{
    checks += 1
    if !condition {
        failures += 1
        print("  FAIL \(currentTest) (\(file):\(line)) \(message())")
    }
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T,
                               file: StaticString = #fileID, line: UInt = #line)
{
    expect(actual == expected, "got \(actual), expected \(expected)", file: file, line: line)
}

func test(_ name: String, _ body: () throws -> Void) {
    currentTest = name
    do { try body() } catch {
        failures += 1
        print("  FAIL \(name): threw \(error)")
    }
}
