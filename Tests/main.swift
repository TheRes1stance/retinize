import Foundation

// A small test runner: XCTest and Swift Testing come with Xcode, and Retinize
// builds with the Command Line Tools alone. Run with ./build.sh --test.

sizeTests()
overrideTests()
modeTests()
toggleTests()
storeTests()

print("\(checks) checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
